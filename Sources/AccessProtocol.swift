import Foundation
import Security

let serviceID = "tw.roga.SDMedic.Access"
let accessVersion = "1.1.0"

// Derive the pin from our own running, signed executable, never from an XPC request.
func peerRequirement(_ identifier: String) throws -> String {
  var code: SecCode?
  var disk: SecStaticCode?
  var properties: CFDictionary?
  guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
    SecCodeCopyStaticCode(code, [], &disk) == errSecSuccess, let disk,
    SecCodeCopySigningInformation(disk, SecCSFlags(rawValue: kSecCSSigningInformation), &properties)
      == errSecSuccess,
    let team = (properties as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
    team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
  else { throw Failure("SDMedic requires an Apple code signing identity.") }
  return
    "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\" and ! (entitlement[\"com.apple.security.get-task-allow\"] exists)"
}

@objc(SDMedicAccessProtocol) protocol AccessProtocol {
  func ping(_ reply: @escaping (String) -> Void)
  func acquire(
    _ device: String, token: UInt64, size: Int64, write: Bool,
    reply: @escaping (FileHandle?, Int32, String) -> Void)
}

func validDevice(_ name: String, _ token: UInt64, _ size: Int64) -> Bool {
  token != 0 && size > 0 && name.utf8.count <= 12 && name.hasPrefix("disk") && name.utf8.count > 4
    && name.utf8.dropFirst(4).allSatisfy { (48...57).contains($0) }
}
