import CryptoKit
import Foundation

let block = 1024 * 1024
func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
func seconds() -> Double { ProcessInfo.processInfo.systemUptime }
struct BadRead: Error {}
func readAt(_ fd: Int32, _ offset: Int, _ count: Int) throws -> Data {
  var buf = Data(count: count)
  let n = buf.withUnsafeMutableBytes { pread(fd, $0.baseAddress, count, off_t(offset)) }
  if n != count {
    if n < 0 && errno != EIO { throw Failure(String(cString: strerror(errno))) }
    throw BadRead()
  }
  return buf
}
func writeAt(_ fd: Int32, _ pos: Int, _ data: Data) throws {
  let n = data.withUnsafeBytes { pwrite(fd, $0.baseAddress, data.count, off_t(pos)) }
  try require(n == data.count, "Write @ \(pos) • " + String(cString: strerror(errno)))
}
func flush(_ fd: Int32) throws { try require(fsync(fd) == 0, String(cString: strerror(errno))) }
struct ResultRow: Codable, Identifiable {
  var id = UUID(), date = Date()
  var key: String, name: String, size: Int, job: Job
  var map = [Int](repeating: 0, count: 360)
  var read = 0.0, randomRead = 0.0, write = 0.0, randomWrite = 0.0, verified = 0, slow = 0,
    retries = 0, faults = [Int](), mismatches = 0
  var writeSamples = [Double]()
  var accessDenied: Bool?
  var progress = 0.0, elapsed = 0.0, phase = "", notes = "", done = false, failed = false
  var risk: Int {
    if mismatches > 0 || faults.count >= 8 { return 4 }
    if !faults.isEmpty || retries > 0 { return 3 }
    if !done || failed || ![.full, .capacity, .quick, .restore].contains(job) { return 0 }
    if slow > 0 { return 2 }
    return job == .quick ? 5 : 1
  }
  var status: String {
    [
      t("未評估", "Unrated"), t("本次正常", "Passed"), t("注意", "Caution"), t("警告", "Warning"),
      t("危險", "Critical"), t("抽樣正常", "Sample passed"),
    ][risk]
  }
}
final class Stop {
  private let lock = NSLock()
  private var flag = false
  func cancel() {
    lock.lock()
    flag = true
    lock.unlock()
  }
  func check() throws {
    lock.lock()
    defer { lock.unlock() }
    if flag { throw CancellationError() }
  }
}
final class Engine {
  let disk: Disk, stop: Stop, output: (ResultRow) -> Void
  var r: ResultRow, start = seconds(), last = 0.0, lastCheck = 0.0
  var count: Int { (disk.size - 1) / block + 1 }
  var reader = readAt
  init(
    _ d: Disk, _ j: Job, _ stop: Stop = Stop(), _ output: @escaping (ResultRow) -> Void = { _ in }
  ) {
    disk = d
    self.stop = stop
    self.output = output
    r = ResultRow(key: d.key, name: d.label, size: d.size, job: j)
  }
  func update(_ fraction: Double, _ phase: String) throws {
    try stop.check()
    let now = seconds()
    if now - lastCheck > 0.35 {
      try disk.check()
      lastCheck = now
    }
    r.progress = fraction
    r.phase = phase
    r.elapsed = now - start
    if now - last > 0.12 {
      last = now
      output(r)
    }
  }
  func mark(_ i: Int, _ value: Int) {
    let a = i * r.map.count / count
    let b = max(a + 1, (i + 1) * r.map.count / count)
    for k in a..<b { r.map[k] = max(value, r.map[k]) }
  }
  func length(_ i: Int) -> Int { min(block, disk.size - i * block) }
  func execute(url: URL? = nil, part: String = "") -> ResultRow {
    do {
      let j = r.job
      try update(0, j.title)
      if let url, !disk.image { try separate(url, disk) }
      if j == .copyRepair, let url {
        r.notes = try disk.repairCopy(in: url)
      } else if j.managed {
        r.notes = try disk.manage(j, part)
      } else {
        if j == .restore {
          guard let url, try Disk.file(url).size == disk.size else {
            throw Failure("Image size mismatch")
          }
        }
        let fd = try disk.handle(write: j.writes, unmount: j == .backup)
        defer { close(fd) }
        start = seconds()
        switch j {
        case .full, .quick, .speed: try scan(fd)
        case .capacity, .restore: try fill(fd, url)
        case .backup, .carve:
          guard let url else { throw Failure("Missing destination") }
          if j == .backup {
            try separate(url, disk)
            try backup(fd, url)
          } else {
            try carve(fd, url)
          }
        default: break
        }
        try disk.check()
      }
      r.progress = 1
      r.done = true
      r.phase = t("已完成", "Complete")
    } catch is CancellationError {
      r.phase = t("已停止", "Stopped")
      if r.job.writes {
        r.notes = t("寫入已中止，卡內資料可能已毀損。", "Write interrupted. Card contents may be damaged.")
      }
    } catch {
      r.phase = t("作業中止", "Aborted")
      r.failed = true
      r.accessDenied = error is MediaAccessError
      r.notes += "\n" + error.localizedDescription
    }
    r.elapsed = seconds() - start
    return r
  }
  func scan(_ fd: Int32) throws {
    let speed = r.job == .speed
    let n = min(count, r.job == .quick ? 128 : speed ? 512 : count)
    let began = seconds()
    var total = 0
    var streak = 0
    for k in 0..<n {
      try update(Double(k) / Double(n), r.job.title)
      let i = r.job == .quick ? k * (count - 1) / max(n - 1, 1) : k
      let t0 = seconds()
      do {
        _ = try reader(fd, i * block, length(i))
        let slow = seconds() - t0 > 0.25
        if slow { r.slow += 1 }
        mark(i, slow ? 2 : 1)
        total += length(i)
        streak = 0
      } catch is BadRead {
        try disk.check()
        r.faults.append(i * block)
        mark(i, 3)
        streak += 1
        try require(streak < 8, t("連續讀取失敗，請優先救援", "Repeated failures. Rescue your data first."))
      }
      r.read = Double(total) / 1e6 / max(seconds() - began, 0.000001)
    }
    if speed && disk.size >= 4096 {
      let time = seconds()
      for _ in 0..<128 {
        try update(0.99, t("隨機讀取", "Random reads"))
        _ = try reader(fd, Int.random(in: 0..<disk.size / 4096) * 4096, 4096)
      }
      r.randomRead = 128 * 4096 / 1e6 / (seconds() - time)
    }
  }
  func fill(_ fd: Int32, _ source: URL?) throws {
    try require(
      (r.job == .restore && source != nil) || (r.job == .capacity && source == nil),
      "Invalid write mode")
    let file = try source.map { try FileHandle(forReadingFrom: $0) }
    defer { try? file?.close() }
    if let file {
      try require(try file.seekToEnd() == disk.size, "Wrong size")
    } else if disk.size >= 4096 {
      let time = seconds()
      for _ in 0..<128 {
        try update(0, t("隨機寫入", "Random writes"))
        var data = Data(count: 4096)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, 4096) }
        try writeAt(fd, Int.random(in: 0..<disk.size / 4096) * 4096, data)
      }
      try flush(fd)
      r.randomWrite = 128 * 4096 / 1e6 / (seconds() - time)
    }
    var hashes = [Data]()
    var segment = seconds()
    var segmentBytes = 0
    let time = seconds()
    for i in 0..<count {
      try update(0.5 * Double(i) / Double(count), t("循序寫入", "Writing"))
      let n = length(i)
      var data = Data(count: n)
      if let file {
        data = try readAt(file.fileDescriptor, i * block, n)
      } else {
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
      }
      hashes.append(digest(data))
      try writeAt(fd, i * block, data)
      segmentBytes += n
      if (i + 1) % max(1, count / 120) == 0 || i + 1 == count {
        r.writeSamples.append(Double(segmentBytes) / 1e6 / max(0.000001, seconds() - segment))
        segmentBytes = 0
        segment = seconds()
      }
      r.write = Double(i * block + n) / 1e6 / (seconds() - time)
    }
    try flush(fd)
    r.write = Double(disk.size) / 1e6 / (seconds() - time)
    let verify = seconds()
    for i in 0..<count {
      try update(0.5 + 0.5 * Double(i) / Double(count), t("讀回比對 SHA-256", "Verifying SHA-256"))
      do {
        if try digest(reader(fd, i * block, length(i))) == hashes[i] {
          r.verified += length(i)
          mark(i, 1)
        } else {
          r.mismatches += 1
          mark(i, 3)
          r.faults.append(i * block)
        }
      } catch is BadRead {
        r.faults.append(i * block)
        mark(i, 3)
      }
      r.read = Double(i * block + length(i)) / 1e6 / (seconds() - verify)
    }
    try require(
      r.faults.isEmpty,
      t("驗證失敗，可能為擴容卡或媒體故障。請停用。", "Mismatch. Possible fake capacity or device failure."))
  }
}
