import SwiftUI
import UniformTypeIdentifiers

func choose(_ folder: Bool = false) -> URL? {
  let panel = NSOpenPanel()
  panel.canChooseDirectories = folder
  panel.canChooseFiles = !folder
  panel.canCreateDirectories = folder
  panel.allowsMultipleSelection = false
  return panel.runModal() == .OK ? panel.url : nil
}
final class Model: ObservableObject {
  let permissions = PermissionModel()
  @Published var detail: ResultRow?
  @Published var disks = [Disk]()
  @Published var selected: Disk?
  @Published var result: ResultRow?
  @Published var rows = [ResultRow]()
  @Published var busy = false
  @Published var scanning = false
  @Published var error = ""
  @Published var page = 0
  @Published var part = ""
  @Published var pending: Job?
  @Published var phrase = ""
  @Published var stopping = false
  var input: URL?, stop = Stop(), history: History?
  var active: Bool { busy && result?.job.managed == false }
  func checkPermissions() {
    guard !busy, !scanning, pending == nil, !permissions.busy else { return }
    let previouslyDenied = permissions.check.denied
    permissions.test(selected, hasMedia: !disks.isEmpty) { [weak self] result in
      guard let self, !self.busy, self.pending == nil else { return }
      if result.denied && !previouslyDenied { self.page = 5 }
    }
  }
  func setup() {
    do {
      let dir = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("SDMedic")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      history = try History(dir.appendingPathComponent("history.sqlite").path)
      rows = try history?.rows() ?? []
    } catch { self.error = error.localizedDescription }
    refresh()
  }
  func select(_ d: Disk?) {
    permissions.reset()
    selected = d
    part = d?.volumes.first(where: { $0.supported })?.id ?? ""
    result = nil
    if !scanning { checkPermissions() }
  }
  func refresh(keepResult: Bool = false) {
    if scanning || busy || pending != nil { return }
    scanning = true
    DispatchQueue.global().async {
      let list = Result { try Disk.list() }
      DispatchQueue.main.async {
        defer {
          self.scanning = false
          self.checkPermissions()
        }
        if self.busy || self.pending != nil { return }
        do {
          self.disks = try list.get()
          if self.selected?.image != true && !self.disks.contains(where: { $0 == self.selected }) {
            let old = self.selected
            let report = self.result
            self.select(
              self.disks.count == 1
                ? self.disks.first : self.disks.first(where: { $0.token == old?.token }))
            if keepResult && self.selected?.token == old?.token {
              self.result = report
            } else if keepResult {
              self.detail = report
            }
          }
        } catch {
          self.disks = []
          if self.selected?.image != true { self.select(nil) }
          self.error = error.localizedDescription
        }
      }
    }
  }
  func openImage() {
    guard let url = choose() else { return }
    do {
      select(try Disk.file(url))
      page = 0
    } catch { self.error = error.localizedDescription }
  }
  func prepare(_ j: Job) {
    guard let d = selected, !busy, !scanning else { return }
    guard !permissions.busy else { return }
    if !d.image && permissions.checking {
      error = t("正在檢查權限，完成後請再試一次。", "Checking permissions. Try again when finished.")
      return
    }
    if !d.image && !j.managed && !Background.ready {
      page = 5
      permissions.refresh()
      return
    }
    input = nil
    do {
      if [.backup, .restore, .carve, .copyRepair].contains(j) {
        guard let url = choose(j != .restore) else { return }
        try separate(url, d)
        if j == .restore {
          try require(
            try Disk.file(url).size == d.size, t("映像必須與裝置容量相同", "Image must match device size"))
        }
        input = url
      }
      try require(selected == d, "Media changed")
      if j.writes {
        phrase = ""
        pending = j
      } else {
        begin(j)
      }
    } catch { self.error = error.localizedDescription }
  }
  func begin(_ j: Job) {
    guard let d = selected, !busy else { return }
    if j.writes && (phrase != d.id || pending != j || !d.writable) { return }
    pending = nil
    busy = true
    QuitGuard.running = true
    NSApp.windows.first(where: { $0.title == "SDMedic" })?.standardWindowButton(.closeButton)?
      .isEnabled = false
    stopping = false
    stop = Stop()
    let url = input
    let vol = part
    let engine = Engine(d, j, stop) { row in DispatchQueue.main.async { self.result = row } }
    result = engine.r
    DispatchQueue.global(qos: .userInitiated).async {
      let row = engine.execute(url: url, part: vol)
      DispatchQueue.main.async {
        QuitGuard.running = false
        NSApp.windows.first(where: { $0.title == "SDMedic" })?.standardWindowButton(.closeButton)?
          .isEnabled = true
        self.busy = false
        self.result = row
        self.rows.insert(row, at: 0)
        do { try self.history?.add(row) } catch { self.error = error.localizedDescription }
        if j.writes || j == .backup {
          self.refresh(keepResult: true)
        } else if row.accessDenied == true {
          self.checkPermissions()
        }
      }
    }
  }
  func save(_ row: ResultRow, _ ext: String) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "SDMedic-\(row.job.rawValue).\(ext)"
    if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try row.export(url) } catch { self.error = error.localizedDescription }
  }
}

final class QuitGuard: NSObject, NSApplicationDelegate {
  static var running = false
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if !Self.running { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = t("請先停止作業或等待完成", "Stop the task or wait for it to finish")
    alert.runModal()
    return .terminateCancel
  }
}
