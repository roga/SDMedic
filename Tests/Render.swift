import SwiftUI

// Render the actual dashboard with fixtures. No mounted disks or personal history are loaded.
@main struct Render {
  @MainActor static func main() throws {
    _ = NSApplication.shared
    NSApp.appearance = NSAppearance(named: .aqua)
    let m = Model()
    let disk = Disk(
      id: "disk9", name: "SDXC • Demo", bus: "USB", size: 128_000_000_000, token: 12,
      writable: true,
      volumes: [
        Volume(id: "disk9s1", name: "CAMERA", format: "exFAT", size: 127_999_999_000, uuid: "")
      ])
    m.selected = disk
    m.part = disk.volumes[0].id
    m.permissions.status = .enabled
    m.permissions.serviceReply = t("連線成功", "Connected")
    m.permissions.check = PrivacyCheck(files: .available, full: .available, connected: true)

    let folder = URL(fileURLWithPath: "docs/screenshots", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func capture(_ name: String, page: Int, height: CGFloat = 680) throws {
      m.page = page
      let view = NSHostingView(rootView: Dashboard(m: m).frame(width: 1000, height: height))
      view.frame = NSRect(x: 0, y: 0, width: 1000, height: height)
      view.layoutSubtreeIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: folder.appendingPathComponent(name + ".png"))
    }

    try capture("diagnostics", page: 0)
    try capture("repair", page: 2, height: 755)
    try capture("permissions", page: 5)
    var scan = ResultRow(key: disk.key, name: disk.label, size: disk.size, job: .full)
    scan.phase = t("完整讀取掃描", "Full read scan")
    scan.progress = 0.75
    scan.elapsed = 1106
    scan.read = 86.8
    scan.slow = 3
    scan.faults = [51_200 * block]
    scan.map = (0..<360).map { i in
      if i >= 270 { return 0 }
      if i == 150 { return 3 }
      return [42, 149, 216].contains(i) ? 2 : 1
    }
    m.busy = true
    m.result = scan
    try capture("scan", page: 0)
  }
}
