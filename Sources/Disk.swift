import Foundation
import IOKit

var english: Bool { UserDefaults.standard.bool(forKey: "english") }
func t(_ zh: String, _ en: String) -> String { english ? en : zh }
func bytes(_ n: Int) -> String {
  ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
}
struct Failure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
func require(_ condition: Bool, _ error: String) throws {
  if !condition { throw Failure(error) }
}
struct MediaAccessError: LocalizedError {
  let device: String
  let raw: Bool
  var errorDescription: String? {
    if raw {
      return device + " • "
        + t(
          "背景服務無法開啟原始裝置。請至「權限管理」查看磁碟存取設定。",
          "Raw access denied to the service. Review disk access in Permissions.")
    }
    return device + " • "
      + t("請檢查 SDMedic 的卸除式卷宗權限。", "Check SDMedic’s removable volumes permission.")
  }
}
func checkVolumeDirectory(_ path: String, device: String) throws {
  // Ask for removable volume consent in the interactive user's app before
  // unmounting. Do not enumerate directory entries or open user files.
  let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
  if fd >= 0 {
    close(fd)
    return
  }
  let code = errno
  if code == EPERM || code == EACCES { throw MediaAccessError(device: device, raw: false) }
  // A damaged filesystem may not be readable. Raw recovery is still useful.
}
typealias Dict = [String: Any]
let diskutil = "/usr/sbin/diskutil"

@discardableResult func run(_ path: String, _ args: [String]) throws -> Data {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  p.standardOutput = pipe
  p.standardError = pipe
  try p.run()
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  if p.terminationStatus != 0 {
    throw Failure(String(decoding: data.suffix(1800), as: UTF8.self) + " (\(p.terminationStatus))")
  }
  return data
}
func properties(_ args: [String], _ path: String = diskutil) throws -> Dict {
  let data = try run(path, args)
  guard let d = try PropertyListSerialization.propertyList(from: data, format: nil) as? Dict else {
    throw Failure("Invalid plist")
  }
  return d
}
func info(_ id: String) throws -> Dict { try properties(["info", "-plist", id]) }
func rootDisks() throws -> Set<String> {
  let d = try info("/")
  var roots = Set<String>()
  if let stores = d["APFSPhysicalStores"] as? [Dict] {
    for store in stores {
      guard let part = store["APFSPhysicalStore"] as? String,
        let parent = try info(part)["ParentWholeDisk"] as? String
      else { throw Failure("Unknown startup disk") }
      roots.insert(parent)
    }
  } else if d["VirtualOrPhysical"] as? String == "Physical",
    let parent = d["ParentWholeDisk"] as? String
  {
    roots.insert(parent)
  }
  try require(!roots.isEmpty, "Unknown startup disk")
  return roots
}
struct Volume: Identifiable, Equatable {
  let id: String, name: String, format: String, size: Int, uuid: String
  var supported: Bool {
    ["exfat", "msdos", "dos_fat_16", "dos_fat_32", "windows_fat_32", "fat32", "fat16"].contains(
      format.lowercased())
  }
}
struct Disk: Identifiable, Equatable {
  let id: String, name: String, bus: String, size: Int, token: UInt64, writable: Bool,
    volumes: [Volume]
  var image: Bool { token == 0 }
  var backupKey: String { image ? id : "\(id)-\(token)-\(size)" }
  var key: String { "\(name) · \(size) · " + volumes.map(\.uuid).joined(separator: ",") }
  var label: String { "\(name) · \(bytes(size))" }
  static func file(_ url: URL) throws -> Disk {
    var st = stat()
    try require(
      lstat(url.path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_size > 0, "Invalid image"
    )
    return Disk(
      id: url.path, name: url.lastPathComponent, bus: "IMG", size: Int(st.st_size), token: 0,
      writable: false, volumes: [])
  }
  static func list() throws -> [Disk] {
    let roots = try rootDisks()
    let rows =
      try properties(["list", "-plist", "physical"])["AllDisksAndPartitions"] as? [Dict] ?? []
    return try rows.compactMap { row -> Disk? in
      guard let id = row["DeviceIdentifier"] as? String, !roots.contains(id), mediaID(id) != 0
      else { return nil }
      let token = mediaID(id)
      let d = try info(id)
      guard token != 0, d["VirtualOrPhysical"] as? String == "Physical",
        d["WholeDisk"] as? Bool == true,
        d["Removable"] as? Bool == true, d["SystemImage"] as? Bool != true,
        let size = d["TotalSize"] as? Int, size > 0, let bus = d["BusProtocol"] as? String,
        d["Internal"] as? Bool == false || bus.lowercased().contains("secure digital")
      else { return nil }
      var rows = row["Partitions"] as? [Dict] ?? []
      if rows.isEmpty { rows = [row] }
      let parts = try rows.map { entry -> Volume in
        guard let part = entry["DeviceIdentifier"] as? String else {
          throw Failure("Missing partition")
        }
        let v = try info(part)
        try require(
          v["ParentWholeDisk"] as? String == id && v["MountPoint"] as? String != "/", "Invalid disk"
        )
        return Volume(
          id: part, name: v["VolumeName"] as? String ?? "",
          format: v["FilesystemType"] as? String ?? entry["Content"] as? String ?? "—",
          size: entry["Size"] as? Int ?? 0, uuid: v["VolumeUUID"] as? String ?? "")
      }
      try require(mediaID(id) == token, "Device changed")
      return Disk(
        id: id, name: d["IORegistryEntryName"] as? String ?? id, bus: bus, size: size, token: token,
        writable: d["WritableMedia"] as? Bool == true, volumes: parts)
    }
  }
  func check() throws {
    if !image { try require(mediaID(id) == token, t("媒體已移除或更換", "Media removed or replaced")) }
  }
  func validate(unmounted: Bool = false) throws {
    try check()
    if image { return }
    guard let current = try Disk.list().first(where: { $0.id == id }) else {
      throw Failure("Device removed")
    }
    if unmounted {
      // Volume labels and filesystem names may disappear on unmount.
      try require(
        current.token == token && current.size == size && current.writable == writable
          && current.volumes.map(\.id) == volumes.map(\.id)
          && current.volumes.map(\.size) == volumes.map(\.size), "Device changed")
    } else {
      try require(current == self, "Device changed. Refresh.")
    }
  }
  #if !DAEMON
    func mountedAccess() throws -> Bool {
      for part in volumes {
        let volume = try info(part.id)
        try require(volume["ParentWholeDisk"] as? String == id, "Volume changed")
        if let mount = volume["MountPoint"] as? String, mount.hasPrefix("/Volumes/") {
          try checkVolumeDirectory(mount, device: id)
          return true
        }
      }
      return false
    }
    func handle(write: Bool = false, unmount: Bool = false) throws -> Int32 {
      if image {
        try require(!write, "Read-only image")
        let fd = open(id, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Failure(String(cString: strerror(errno))) }
        return fd
      }
      try validate()
      try Background.ping()
      _ = try mountedAccess()
      try check()
      if write || unmount {
        try require(!write || writable, "Read only")
        try run(diskutil, ["unmountDisk", id])
        try validate(unmounted: true)
      }
      let fd = try Background.acquire(self, write: write)
      do {
        try check()
        if write || unmount {
          try validate(unmounted: true)
          for part in volumes {
            let mount = try info(part.id)["MountPoint"] as? String ?? ""
            try require(mount.isEmpty, "Volume mounted")
          }
        }
      } catch {
        close(fd)
        throw error
      }
      _ = fcntl(fd, F_NOCACHE, 1)
      return fd
    }
    func manage(_ job: Job, _ part: String) throws -> String {
      try validate()
      try require(!image && (!job.writes || writable), "Read only")
      var args: [String]
      switch job {
      case .fat, .exfat:
        args = ["eraseDisk", job == .fat ? "FAT32" : "ExFAT", "SDMEDIC", "MBRFormat", id]
      case .verify, .repair:
        try require(
          volumes.contains { $0.id == part && $0.supported }, "Select a FAT / exFAT volume")
        args = [job == .verify ? "verifyVolume" : "repairVolume", part]
      default: throw Failure("Unsupported")
      }
      try check()
      var data = try run(diskutil, args)
      if job == .repair {
        try check()
        data.append(try run(diskutil, ["verifyVolume", part]))
      }
      return String(decoding: data, as: UTF8.self)
    }
  #endif
}

func separate(_ url: URL, _ disk: Disk) throws {
  if disk.image { return }
  let real = url.resolvingSymlinksInPath()
  guard let volume = try real.resourceValues(forKeys: [.volumeURLKey]).volume else {
    throw Failure("Unknown volume")
  }
  let d = try info(volume.path)
  let parents = try (d["APFSPhysicalStores"] as? [Dict] ?? []).map {
    try info($0["APFSPhysicalStore"] as? String ?? "")["ParentWholeDisk"] as? String
  }
  try require(
    d["ParentWholeDisk"] as? String != disk.id && !parents.contains(disk.id),
    t("請使用另一個磁碟", "Choose a different disk"))
}
