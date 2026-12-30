import Foundation

class Harness: NSObject, NSXPCListenerDelegate, AccessProtocol {
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
    c.exportedInterface = NSXPCInterface(with: AccessProtocol.self)
    c.exportedObject = self
    c.resume()
    return true
  }
  func ping(_ reply: @escaping (String) -> Void) { reply(accessVersion) }
  func acquire(
    _ device: String, token: UInt64, size: Int64, write: Bool,
    reply: @escaping (FileHandle?, Int32, String) -> Void
  ) {
    guard !write && validDevice(device, token, size) else {
      reply(nil, EPERM, "Rejected")
      return
    }
    reply(FileHandle(forReadingAtPath: "/dev/null"), 0, "")
  }
}
@main struct XPCTest {
  static func main() throws {
    let harness = Harness()
    let listener = NSXPCListener.anonymous()
    let pin = try peerRequirement("tw.roga.SDMedic.XPCTest")
    listener.setConnectionCodeSigningRequirement(pin)
    listener.delegate = harness
    listener.resume()
    defer {
      listener.invalidate()
      withExtendedLifetime(harness) {}
    }
    for accepted in [true, false] {
      let c = NSXPCConnection(listenerEndpoint: listener.endpoint)
      c.remoteObjectInterface = NSXPCInterface(with: AccessProtocol.self)
      c.setCodeSigningRequirement(try accepted ? pin : peerRequirement("tw.roga.SDMedic.Other"))
      c.resume()
      defer { c.invalidate() }
      let proxy =
        c.synchronousRemoteObjectProxyWithErrorHandler { error in
          if accepted { fatalError(error.localizedDescription) }
        } as! AccessProtocol
      var pinged = false
      proxy.ping { pinged = $0 == accessVersion }
      precondition(pinged == accepted)
      if accepted {
        for write in [false, true] {
          var checked = false
          proxy.acquire("disk99", token: 1, size: 512, write: write) { file, code, _ in
            if write {
              precondition(file == nil && code == EPERM)
            } else {
              precondition(
                file != nil && fcntl(file!.fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY)
            }
            checked = true
          }
          precondition(checked)
        }
      }
    }
    print("PASS signed XPC interface, read-only descriptor, denied write and wrong peer")
  }
}
