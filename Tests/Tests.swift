import Foundation
import PDFKit

@main struct Tests {
  static func main() throws {
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: work, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: work) }
    try checkVolumeDirectory(work.path, device: "disk99")
    try require(validDevice("disk99", 1, 512), "Invalid device")
    for name in ["disk", "disk1s1", "/dev/disk4", "disk1/..", "disk99\n", "disk-1"] {
      precondition(!validDevice(name, 1, 512))
    }
    precondition(!validDevice("disk99", 0, 512) && !validDevice("disk99", 1, 0))
    print("PASS directory preflight and XPC device input checks")
    let file = work.appendingPathComponent("test.img")
    var data = Data(repeating: 42, count: 4 * block + 512)
    data.replaceSubrange(block - 2..<block + 5, with: [255, 216, 255, 4, 5, 255, 217])
    data.replaceSubrange(2 * block - 6..<2 * block + 4, with: "%PDF-%%EOF".utf8)
    try data.write(to: file)
    let d = try Disk.file(file)
    let physical = Disk(
      id: "disk99", name: "Demo", bus: "USB", size: block, token: 1, writable: true, volumes: [])
    for files in [true, false] {
      for full in [true, false] {
        let report = PrivacyCheck.inspect(
          disk: physical, hasMedia: true, service: true, ping: {},
          volume: { _ in
            if !files { throw MediaAccessError(device: "disk99", raw: false) }
            return true
          }, raw: { _ in if !full { throw MediaAccessError(device: "disk99", raw: true) } })
        precondition(report.passed == (files && full) && report.denied == (!files || !full))
        precondition(
          report.files == (files ? .available : .denied)
            && report.full == (full ? .available : .denied))
      }
    }
    let offline = PrivacyCheck.inspect(
      disk: physical, hasMedia: true, service: false, volume: { _ in true })
    precondition(offline.files == .available && offline.full == .noService && !offline.denied)
    let absent = PrivacyCheck.inspect(disk: nil, hasMedia: false, service: false)
    precondition(absent.files == .noCard && !absent.denied)
    let unmounted = PrivacyCheck.inspect(
      disk: physical, hasMedia: true, service: true, ping: {}, volume: { _ in false },
      raw: { _ in throw Failure("device removed") })
    precondition(
      unmounted.files == .unmounted && unmounted.full == .unavailable && !unmounted.denied)
    print(
      "PASS four access combinations, missing service, absent and unmounted media, device error")
    let scan = Engine(d, .full).execute()
    precondition(scan.risk == 1 && scan.map.allSatisfy { $0 == 1 })
    precondition(Engine(d, .quick).execute().risk == 5)
    precondition(Engine(d, .speed).execute().randomRead > 0)
    precondition(Engine(d, .capacity).execute().failed)
    precondition(Engine(d, .fat).execute().failed)
    let err = Engine(d, .full)
    err.reader = { fd, pos, n in
      if pos == block { throw BadRead() }
      return try readAt(fd, pos, n)
    }
    let row = err.execute()
    precondition(row.faults == [block] && row.risk == 3)
    print("PASS scans, speed, read errors and write protection")
    let recovery = Engine(d, .carve).execute(url: work)
    precondition(recovery.notes.hasPrefix("2 • "))
    let fd = open(file.path, O_RDONLY)
    defer { close(fd) }
    let img = work.appendingPathComponent("SDMedic.img")
    let e = Engine(d, .backup)
    e.reader = { fd, pos, n in
      if pos == block { e.stop.cancel() }
      return try readAt(fd, pos, n)
    }
    let partial = e.execute(url: work)
    precondition(!partial.done)
    let resumed = Engine(d, .backup).execute(url: work)
    let copy = try Data(contentsOf: img)
    precondition(resumed.done && copy == data)
    precondition(Engine(d, .backup).execute(url: work).failed)
    let dest = work.appendingPathComponent("rescue")
    try fm.createDirectory(at: dest, withIntermediateDirectories: false)
    let bad = Engine(d, .backup)
    bad.reader = err.reader
    let result = bad.execute(url: dest)
    precondition(result.faults == [block] && result.retries == 256)
    let rescued = try Data(contentsOf: dest.appendingPathComponent("SDMedic.img"))
    data.replaceSubrange(block..<block + 4096, with: Data(count: 4096))
    precondition(rescued == data)
    print("PASS file carving across blocks, resume, no overwrite, rescue hole map")
    let target = open(img.path, O_RDWR)
    defer { close(target) }
    let fill = Engine(d, .capacity)
    try fill.fill(target, nil)
    precondition(fill.r.verified == d.size && fill.r.randomWrite > 0)
    let fake = Engine(d, .capacity)
    fake.reader = { fd, _, n in try readAt(fd, 0, n) }
    do {
      try fake.fill(target, nil)
      fatalError("missed aliasing")
    } catch { precondition(fake.r.mismatches == 4) }
    let restore = Engine(d, .restore)
    try restore.fill(target, file)
    let restored = try Data(contentsOf: img)
    precondition(restored == copy)
    print("PASS random writes, full verification, alias detection, restore")
    let db = try History(":memory:")
    try db.add(row)
    let rows = try db.rows()
    precondition(rows.first?.faults == [block])
    for ext in ["pdf", "json", "html"] {
      let url = work.appendingPathComponent("report." + ext)
      try row.export(url)
      let contents = try Data(contentsOf: url)
      precondition(contents.count > 200)
      if ext == "pdf" {
        precondition(PDFDocument(data: contents)?.string?.contains("SDMedic") == true)
      }
    }
    print("PASS SQLite, HTML, PDF and JSON")
  }
}
