import ServiceManagement
import SwiftUI

@main
struct SDMedic: App {
  @NSApplicationDelegateAdaptor(QuitGuard.self) var appDelegate
  @StateObject var m = Model()
  init() {
    let args = CommandLine.arguments
    if args.count == 2 && args[1] == "--check-access" {
      do {
        let disks = try Disk.list()
        let result = PrivacyCheck.inspect(
          disk: disks.count == 1 ? disks.first : nil, hasMedia: !disks.isEmpty,
          service: Background.ready)
        print(
          "XPC", result.connected, "FilesAndFolders", result.files.rawValue, "FullDiskAccess",
          result.full.rawValue)
        if !result.notes.isEmpty { print(result.notes) }
        exit(result.passed ? 0 : result.denied ? 2 : 1)
      } catch {
        print(error.localizedDescription)
        exit(1)
      }
    }
    if args.count == 2 && ["--service-status", "--register-service"].contains(args[1]) {
      do {
        let service = Background.service
        if args[1] == "--register-service" && [.notRegistered, .notFound].contains(service.status) {
          try Background.register()
        }
        switch service.status {
        case .enabled:
          try Background.ping()
          print("Approved. XPC service connected.")
        case .requiresApproval: print("Awaiting administrator approval in Login Items.")
        case .notRegistered, .notFound: print("No service registration found.")
        default: throw Failure("Service unavailable")
        }
        exit(0)
      } catch {
        fputs(error.localizedDescription + "\n", stderr)
        exit(1)
      }
    }
    if args.count > 1 && ["--list", "--scan", "--quick"].contains(args[1]) {
      do {
        if args[1] == "--list" {
          for d in try Disk.list() { print(d.id, d.label, d.volumes.map(\.format)) }
          exit(0)
        }
        try require(args.count == 3, "--scan IMAGE | diskN")
        let d: Disk
        if args[2].range(of: "^disk[0-9]+$", options: .regularExpression) != nil {
          guard let device = try Disk.list().first(where: { $0.id == args[2] }) else {
            throw Failure("Missing removable media")
          }
          d = device
        } else {
          d = try Disk.file(URL(fileURLWithPath: args[2]))
        }
        let r = Engine(d, args[1] == "--scan" ? .full : .quick).execute()
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        FileHandle.standardOutput.write(try e.encode(r))
        exit(!r.done ? 1 : r.faults.isEmpty ? 0 : 2)
      } catch {
        fputs(error.localizedDescription + "\n", stderr)
        exit(1)
      }
    }
  }
  var body: some Scene {
    Window("SDMedic", id: "main") {
      Dashboard(m: m).onAppear {
        if !Background.ready { m.page = 5 }
        m.setup()
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        if !m.permissions.checking && !m.permissions.busy && !m.scanning && !m.busy
          && m.selected?.image != true
        {
          m.refresh()
        }
      }
      .onReceive(
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)
      ) { _ in m.refresh() }
      .onReceive(
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)
      ) { _ in m.refresh() }
    }.defaultSize(width: 1010, height: 760).windowResizability(.contentMinSize)
      .commands {
        CommandGroup(replacing: .appInfo) {
          Button(t("關於 SDMedic", "About SDMedic")) {
            NSApp.orderFrontStandardAboutPanel(options: [.credits: Maintainer.credits])
          }
        }
      }
  }
}
