import Foundation

// These are capability checks, not a readout of macOS's private consent database.
enum Capability: String {
  case idle, available, denied, noCard, chooseCard, unmounted, noService, unavailable
  var label: String {
    switch self {
    case .idle: return t("待檢查", "Pending")
    case .available: return t("可存取", "Available")
    case .denied: return t("存取遭拒", "Denied")
    case .noCard: return t("請插入記憶卡", "Insert a card")
    case .chooseCard: return t("請選擇記憶卡", "Select a card")
    case .unmounted: return t("卷宗未掛載", "No mounted volume")
    case .noService: return t("需連線背景服務", "Service required")
    case .unavailable: return t("無法確認", "Inconclusive")
    }
  }
}

struct PrivacyCheck {
  var files = Capability.idle
  var full = Capability.idle
  var connected = false
  var notes = [String]()
  var denied: Bool { files == .denied || full == .denied }
  var passed: Bool { files == .available && full == .available }
  var summary: String {
    if passed { return t("兩項存取測試都通過", "Both access tests passed") }
    if denied { return t("請檢查遭拒的權限", "Review denied access") }
    if files == .idle { return t("等待權限檢查", "Access check pending") }
    return t("部分權限尚無法確認", "Some permissions are unverified")
  }

  static func inspect(
    disk: Disk?, hasMedia: Bool, service: Bool,
    ping: () throws -> Void = Background.ping,
    volume: (Disk) throws -> Bool = probeVolume,
    raw: (Disk) throws -> Void = probeRaw
  ) -> Self {
    var result = Self()
    if service {
      do {
        try ping()
        result.connected = true
      } catch { result.notes.append(error.localizedDescription) }
    }
    guard let disk, !disk.image else {
      result.files = hasMedia ? .chooseCard : .noCard
      result.full = result.files
      return result
    }
    // Neither check depends on the other being successful.
    do { result.files = try volume(disk) ? .available : .unmounted } catch is MediaAccessError {
      result.files = .denied
    } catch {
      result.files = .unavailable
      result.notes.append(error.localizedDescription)
    }
    if result.connected {
      do {
        try raw(disk)
        result.full = .available
      } catch is MediaAccessError { result.full = .denied } catch {
        result.full = .unavailable
        result.notes.append(error.localizedDescription)
      }
    } else {
      result.full = .noService
    }
    return result
  }

  static func probeVolume(_ disk: Disk) throws -> Bool {
    try disk.check()
    for part in disk.volumes {
      let meta = try info(part.id)
      try require(meta["ParentWholeDisk"] as? String == disk.id, "Device changed")
      guard let path = meta["MountPoint"] as? String, path.hasPrefix("/Volumes/") else { continue }
      let fd = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
      if fd < 0 {
        let code = errno
        if code == EPERM || code == EACCES { throw MediaAccessError(device: disk.id, raw: false) }
        throw Failure(String(cString: strerror(code)))
      }
      close(fd)
      try disk.check()
      return true
    }
    return false
  }

  static func probeRaw(_ disk: Disk) throws {
    try disk.check()
    let fd = try Background.acquire(disk, write: false)
    defer { close(fd) }
    try disk.check()
    let flags = fcntl(fd, F_GETFL)
    try require(flags >= 0 && flags & O_ACCMODE == O_RDONLY, "Invalid access mode")
  }
}
