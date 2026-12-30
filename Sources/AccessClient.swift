import Foundation
import ServiceManagement

enum Background {
  static var service: SMAppService { SMAppService.daemon(plistName: serviceID + ".plist") }
  static var ready: Bool { service.status == .enabled }
  static var missing: String {
    t("請先在「權限管理」安裝並核准背景服務。", "Install and approve the service under Permissions first.")
  }
  static func register() throws {
    try require(
      Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications",
      t("請將 SDMedic.app 放進「應用程式」並從該處重新啟動。", "Install SDMedic in /Applications and reopen it there.")
    )
    let daemon = service
    do { try daemon.register() } catch {
      // macOS can return EPERM even after recording the pending approval.
      guard daemon.status == .requiresApproval else { throw error }
    }
  }
  static func ping() throws {
    let version: String = try request { proxy, finish in proxy.ping { finish(.success($0)) } }
    try require(
      version == accessVersion,
      t("服務版本不同，請移除並重新安裝服務。", "Remove and reinstall the service to update it."))
  }
  static func acquire(_ disk: Disk, write: Bool) throws -> Int32 {
    let handle: FileHandle = try request { proxy, finish in
      proxy.acquire(disk.id, token: disk.token, size: Int64(disk.size), write: write) {
        file, code, reason in
        if let file {
          finish(.success(file))
        } else if code == EPERM || code == EACCES {
          finish(.failure(MediaAccessError(device: disk.id, raw: true)))
        } else {
          finish(.failure(Failure(reason)))
        }
      }
    }
    let fd = fcntl(handle.fileDescriptor, F_DUPFD_CLOEXEC, 0)
    try? handle.close()
    try require(fd >= 0, "Descriptor transfer failed")
    return fd
  }

  // Invoked only by worker queues. A dead service must not freeze the UI.
  static func request<T>(_ invoke: (AccessProtocol, @escaping (Result<T, Error>) -> Void) -> Void)
    throws -> T
  {
    try require(ready, missing)
    let connection = NSXPCConnection(machServiceName: serviceID, options: .privileged)
    connection.setCodeSigningRequirement(try peerRequirement(serviceID))
    connection.remoteObjectInterface = NSXPCInterface(with: AccessProtocol.self)
    let done = DispatchSemaphore(value: 0)
    let lock = NSLock()
    var response: Result<T, Error>?
    let finish: (Result<T, Error>) -> Void = { value in
      lock.lock()
      defer { lock.unlock() }
      if response == nil {
        response = value
        done.signal()
      }
    }
    connection.resume()
    defer { connection.invalidate() }
    guard
      let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
        finish(
          .failure(
            Failure(
              t(
                "背景服務連線失敗。請確認使用本機管理員帳號，並檢查服務核准狀態。",
                "Check service approval and use a local administrator account.") + " "
                + error.localizedDescription)))
      }) as? AccessProtocol
    else { throw Failure("XPC interface unavailable") }
    invoke(proxy, finish)
    guard done.wait(timeout: .now() + 25) == .success else {
      throw Failure(t("背景服務逾時", "Service timed out"))
    }
    lock.lock()
    defer { lock.unlock() }
    return try response!.get()
  }
}
