import Foundation
import SystemConfiguration

func currentAdmin(_ uid: uid_t) -> Bool {
  var active: uid_t = 0
  guard uid != 0, SCDynamicStoreCopyConsoleUser(nil, &active, nil) != nil, active == uid else {
    return false
  }
  var user = uuid_t(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
  var admin = user
  var member: Int32 = 0
  return mbr_uid_to_uuid(uid, &user) == 0 && mbr_gid_to_uuid(80, &admin) == 0
    && mbr_check_membership(&user, &admin, &member) == 0 && member == 1
}

final class AccessService: NSObject, AccessProtocol {
  let owner: uid_t
  init(_ owner: uid_t) { self.owner = owner }
  func ping(_ reply: @escaping (String) -> Void) { reply(accessVersion) }
  func acquire(
    _ device: String, token: UInt64, size: Int64, write: Bool,
    reply: @escaping (FileHandle?, Int32, String) -> Void
  ) {
    guard currentAdmin(owner), validDevice(device, token, size), mediaID(device) == token else {
      reply(nil, 0, "Invalid user or device")
      return
    }
    do {
      // Recompute the physical media and startup disk exclusions in the daemon.
      guard
        let d = try Disk.list().first(where: {
          $0.id == device && $0.token == token && $0.size == size
        })
      else {
        throw Failure("Missing or protected media")
      }
      if write {
        try require(d.writable, "Read-only media")
        for part in d.volumes {
          let v = try info(part.id)
          try require(
            v["ParentWholeDisk"] as? String == device && (v["MountPoint"] as? String ?? "").isEmpty,
            "Device is mounted")
        }
      }
      try d.check()
      let path = "/dev/r" + device
      let fd = open(path, O_CLOEXEC | O_NOFOLLOW | (write ? O_RDWR | O_EXCL : O_RDONLY))
      if fd < 0 {
        let code = errno
        reply(nil, code, String(cString: strerror(code)))
        return
      }
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      var st = stat()
      try require(
        fstat(fd, &st) == 0 && st.st_mode & S_IFMT == S_IFCHR && currentAdmin(owner),
        "Invalid device or session")
      try d.check()
      reply(handle, 0, "")
    } catch { reply(nil, 0, error.localizedDescription) }
  }
}

final class Delegate: NSObject, NSXPCListenerDelegate {
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    let uid = connection.effectiveUserIdentifier
    guard currentAdmin(uid) else { return false }
    connection.exportedInterface = NSXPCInterface(with: AccessProtocol.self)
    connection.exportedObject = AccessService(uid)
    connection.resume()
    return true
  }
}

@main struct Service {
  static func main() throws {
    guard geteuid() == 0 else { exit(1) }
    let listener = NSXPCListener(machServiceName: serviceID)
    listener.setConnectionCodeSigningRequirement(try peerRequirement("tw.roga.SDMedic"))
    let delegate = Delegate()
    listener.delegate = delegate
    listener.resume()
    withExtendedLifetime((listener, delegate)) { dispatchMain() }
  }
}
