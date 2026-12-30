import Foundation

struct Checkpoint: Codable {
  var key: String, token: UInt64, size: Int, inode: UInt64
  var next = 0, pending = [Int](), bad = [Int]()
}
extension Engine {
  func backup(_ fd: Int32, _ folder: URL) throws {
    let dest = folder.appendingPathComponent("SDMedic.img")
    let map = folder.appendingPathComponent("SDMedic.resume")
    let resume = FileManager.default.fileExists(atPath: map.path)
    let target = open(dest.path, O_RDWR | O_NOFOLLOW | (resume ? 0 : O_CREAT | O_EXCL), 0o600)
    try require(
      target >= 0, t("請選擇空資料夾或原續傳資料夾", "Select an empty folder or the original recovery folder"))
    defer { close(target) }
    var st = stat()
    try require(
      fstat(target, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_nlink == 1
        && flock(target, LOCK_EX | LOCK_NB) == 0, "Unsafe destination")
    var state = Checkpoint(
      key: disk.backupKey, token: disk.token, size: disk.size, inode: st.st_ino)
    if resume {
      let saved = try JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: map))
      try require(
        saved.key == state.key && saved.token == state.token && saved.inode == state.inode
          && saved.size == disk.size && (0...count).contains(saved.next)
          && saved.pending.allSatisfy { (0..<count).contains($0) } && st.st_size == disk.size,
        t("媒體或映像已變更，請另選資料夾", "Media or image changed. Choose another folder."))
      state = saved
      for i in 0..<state.next { mark(i, 1) }
      for pos in state.bad { mark(pos / block, 3) }
    } else {
      try require(ftruncate(target, off_t(disk.size)) == 0, "Cannot size image")
    }
    func save() throws {
      try flush(target)
      try JSONEncoder().encode(state).write(to: map, options: .atomic)
    }
    try save()
    do {
      for i in state.next..<count {
        try update(Double(i) / Double(count) * 0.95, t("複製可讀區塊", "Copying readable blocks"))
        do {
          try writeAt(target, i * block, reader(fd, i * block, length(i)))
          mark(i, 1)
        } catch is BadRead {
          try disk.check()
          state.pending.append(i)
          mark(i, 2)
        }
        state.next = i + 1
        if state.next % 128 == 0 { try save() }
      }
      try save()
      let n = state.pending.count
      while let i = state.pending.last {
        var badOffsets = [Int]()
        for offset in stride(from: i * block, to: i * block + length(i), by: 4096) {
          try update(
            1 - 0.05 * Double(state.pending.count) / Double(n),
            t("重試 4 KiB 區段", "Retrying 4 KiB ranges"))
          r.retries += 1
          do {
            try writeAt(target, offset, reader(fd, offset, min(4096, disk.size - offset)))
          } catch is BadRead {
            try disk.check()
            badOffsets.append(offset)
            mark(i, 3)
          }
        }
        state.bad += badOffsets
        state.pending.removeLast()
        try save()
      }
    } catch {
      try? save()
      throw error
    }
    r.faults = state.bad
    r.notes = dest.path
    if !state.bad.isEmpty {
      r.notes += "\n" + t("未讀取區段已留零，映像不完整。", "Incomplete image. Unreadable ranges are zero-filled.")
      try JSONEncoder().encode(state.bad).write(
        to: folder.appendingPathComponent("SDMedic.bad-offsets.json"), options: .withoutOverwriting)
    }
    try FileManager.default.removeItem(at: map)
  }
  func carve(_ fd: Int32, _ folder: URL) throws {
    try require(disk.image, "Use an image")
    let signatures: [(Data, Data, String)] = [
      (Data([255, 216, 255]), Data([255, 217]), "jpg"),
      (Data([137, 80, 78, 71, 13, 10, 26, 10]), Data([73, 69, 78, 68, 174, 66, 96, 130]), "png"),
      (Data("%PDF-".utf8), Data("%%EOF".utf8), "pdf"),
    ]
    let dir = folder.appendingPathComponent("SDMedic-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    var buf = Data()
    var type: Int?
    var found = 0
    for i in 0..<count {
      try update(Double(i) / Double(count), "\(found) • " + Job.carve.title)
      var from = max(0, buf.count - 8)
      buf.append(try reader(fd, i * block, length(i)))
      while !buf.isEmpty {
        try stop.check()
        if let k = type {
          let (_, end, ext) = signatures[k]
          if let hit = buf.range(of: end, in: from..<buf.count) {
            try buf.prefix(hit.upperBound).write(
              to: dir.appendingPathComponent("\(found+1).\(ext)"), options: .withoutOverwriting)
            found += 1
            buf = Data(buf.dropFirst(hit.upperBound))
            type = nil
            from = 0
          } else if buf.count > 64 * block {
            type = nil
            buf = Data(buf.dropFirst(1))
            from = 0
          } else {
            break
          }
        } else {
          var first = buf.count
          for (k, s) in signatures.enumerated() {
            if let hit = buf.range(of: s.0), hit.lowerBound < first {
              first = hit.lowerBound
              type = k
            }
          }
          if type == nil {
            buf = Data(buf.suffix(7))
            break
          }
          buf = Data(buf.dropFirst(first))
          from = 0
        }
      }
    }
    r.notes = "\(found) • \(dir.path)"
  }
}
