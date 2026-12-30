import ServiceManagement
import SwiftUI

final class PermissionModel: ObservableObject {
  @Published var status = Background.service.status
  @Published var busy = false
  @Published var serviceReply = ""
  @Published var check = PrivacyCheck()
  @Published var checking = false
  private var generation = 0
  private let queue = DispatchQueue(label: "tw.roga.SDMedic.privacy", qos: .userInitiated)
  @Published var error = ""
  @Published var confirmRemove = false
  var installed: Bool { status == .enabled || status == .requiresApproval }
  var title: String {
    switch status {
    case .enabled: return t("已核准", "Approved")
    case .requiresApproval: return t("等待系統核准", "Approval required")
    case .notFound: return t("尚無註冊紀錄", "No registration found")
    default: return t("尚未安裝", "Not registered")
    }
  }
  func reset() {
    generation += 1
    checking = false
    check = PrivacyCheck()
    error = ""
  }
  func refresh() {
    let current = Background.service.status
    if current != status {
      reset()
      serviceReply = ""
    }
    status = current
  }
  func registration(remove: Bool) {
    guard !busy else { return }
    busy = true
    reset()
    serviceReply = ""
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result {
        if remove {
          try Background.service.unregister()
        } else {
          try Background.register()
        }
      }
      DispatchQueue.main.async {
        self.busy = false
        self.refresh()
        if case .failure(let error) = result {
          self.error = error.localizedDescription
        } else if !remove && self.status == .requiresApproval {
          SMAppService.openSystemSettingsLoginItems()
        }
      }
    }
  }
  func test(_ disk: Disk?, hasMedia: Bool, finished: @escaping (PrivacyCheck) -> Void) {
    guard !busy else { return }
    refresh()
    generation += 1
    let ticket = generation
    checking = true
    let service = status == .enabled
    queue.async {
      let value = PrivacyCheck.inspect(disk: disk, hasMedia: hasMedia, service: service)
      DispatchQueue.main.async {
        guard ticket == self.generation else { return }
        self.check = value
        self.checking = false
        self.serviceReply =
          service ? (value.connected ? t("連線成功", "Connected") : t("未連線", "Disconnected")) : ""
        finished(value)
      }
    }
  }
}

struct PermissionBadge: View {
  @ObservedObject var p: PermissionModel
  var body: some View {
    let color: Color = p.check.passed ? teal : p.check.denied ? .red : .orange
    if p.checking {
      ProgressView().controlSize(.mini)
    } else {
      Circle().fill(color).frame(width: 8, height: 8).help(p.check.summary)
    }
  }
}
struct PermissionSummary: View {
  @ObservedObject var p: PermissionModel
  let open: () -> Void
  var body: some View {
    Button(action: open) {
      HStack(spacing: 8) {
        PermissionBadge(p: p)
        Text(p.checking ? t("檢查權限中", "Checking access") : p.check.summary)
        Image(systemName: "chevron.right").font(.caption2)
      }.font(.callout).padding(.vertical, 6).padding(.horizontal, 10).background(
        Color.white, in: Capsule())
    }.buttonStyle(.plain)
  }
}
struct Permissions: View {
  @ObservedObject var m: Model
  @ObservedObject var p: PermissionModel
  func row(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label)
      Spacer()
      Text(value.isEmpty ? t("尚未測試", "Not tested") : value).fontWeight(.medium)
        .multilineTextAlignment(.trailing)
    }
  }
  func settings(_ name: String) {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + name)
    {
      NSWorkspace.shared.open(url)
    }
  }
  func entry(_ name: String, _ detail: String, _ state: Capability, _ pane: String) -> some View {
    let color: Color = state == .available ? teal : state == .denied ? .red : .orange
    let symbol =
      state == .available
      ? "checkmark.circle.fill"
      : state == .denied ? "exclamationmark.triangle.fill" : "questionmark.circle.fill"
    return HStack(spacing: 12) {
      Image(systemName: p.checking ? "clock" : symbol).font(.title2).foregroundStyle(
        p.checking ? .gray : color)
      VStack(alignment: .leading, spacing: 4) {
        Text(name).font(.headline)
        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }
      Spacer()
      Text(p.checking ? t("檢查中", "Checking") : state.label).fontWeight(.semibold).foregroundStyle(
        p.checking ? .gray : color)
      Button(t("前往設定", "Settings")) { settings(pane) }
    }
  }
  var privacy: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(p.checking ? t("正在檢查權限…", "Checking permissions…") : p.check.summary).font(
          .title3.bold())
        Spacer()
        Button(t("重新檢查", "Recheck")) { m.checkPermissions() }.buttonStyle(.borderedProminent)
          .disabled(p.checking || m.scanning)
      }
      if let d = m.selected, !d.image { Text(d.label + "  /  " + d.id).font(.callout) }
      if p.check.denied && !p.checking {
        Text(
          t(
            "請按遭拒項目旁的「前往設定」，允許 SDMedic 存取，再回到這個視窗。若 macOS 提示重新啟動，請退出並重開 SDMedic。",
            "Open Settings beside each denied item, allow SDMedic, then return here. Relaunch if macOS asks."
          )
        )
        .fixedSize(horizontal: false, vertical: true).padding(10).frame(
          maxWidth: .infinity, alignment: .leading
        ).background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
      }
      Divider()
      entry(
        t("檔案和檔案夾", "Files and Folders"),
        t("卸除式卷宗 · 開啟已掛載的根目錄", "Removable volumes · Open the mounted root"), p.check.files,
        "FilesAndFolders")
      Divider()
      entry(
        t("完全取用磁碟", "Full Disk Access"),
        t("透過背景服務唯讀開啟原始裝置", "Open the raw device read-only via the service"), p.check.full,
        "AllFiles")
      Text(
        t(
          "顯示實際存取結果，無法直接讀取系統開關。檢查不掃描、不卸載、不寫入。「完全取用磁碟」也涵蓋其他受保護資料，請只授予信任的 App。",
          "These tests check effective access, not system switches. No scan, unmount or write. Full Disk Access includes other protected data. Grant only to trusted apps."
        )
      ).font(.callout).fixedSize(horizontal: false, vertical: true)
      if !p.check.notes.isEmpty {
        Text(p.check.notes.joined(separator: "\n")).foregroundStyle(.red).textSelection(.enabled)
      }
    }.panel()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      privacy
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Label(t("背景服務", "Background service"), systemImage: "lock.shield.fill").font(
            .title3.bold()
          ).foregroundStyle(teal)
          Spacer()
          if p.busy { ProgressView().controlSize(.small) }
          Text(p.title).bold()
        }
        Text(
          t(
            "請從「應用程式」執行 SDMedic。核准後，背景服務會按需啟動，僅接受目前登入的本機管理員使用已簽署的 SDMedic 連線。",
            "Run SDMedic from Applications. After approval, the on-demand service accepts signed SDMedic requests from the active administrator."
          )
        ).fixedSize(horizontal: false, vertical: true)
        HStack {
          if !p.installed {
            Button(t("安裝背景服務", "Install service")) { p.registration(remove: false) }.buttonStyle(
              .borderedProminent)
          }
          Button(t("登入項目與延伸功能", "Login Items")) { SMAppService.openSystemSettingsLoginItems() }
          Spacer()
          if p.installed {
            Button(t("移除服務", "Remove service"), role: .destructive) { p.confirmRemove = true }
          }
        }
        row(t("服務回應", "Service response"), p.serviceReply)
        if !p.error.isEmpty { Text(p.error).foregroundStyle(.red).textSelection(.enabled) }
      }.panel()
    }.disabled(p.busy)
      .onReceive(p.$busy.dropFirst().receive(on: DispatchQueue.main)) { busy in
        if !busy { m.checkPermissions() }
      }
      .alert(t("移除 SDMedic 背景服務？", "Remove the SDMedic service?"), isPresented: $p.confirmRemove) {
        Button(t("取消", "Cancel"), role: .cancel) {}
        Button(t("移除", "Remove"), role: .destructive) { p.registration(remove: true) }
      } message: {
        Text(
          t(
            "移除後，原始裝置作業需重新安裝服務。歷史紀錄和映像檔會保留。",
            "Raw operations will require reinstalling the service. Images and reports are retained."
          ))
      }
  }
}
