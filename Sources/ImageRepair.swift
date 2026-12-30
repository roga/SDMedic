import Foundation

extension Disk {
  // Let macOS operate only on a private copy. Never trust a device identifier
  // from an image header or an unverified attach response.
  func repairCopy(in folder: URL) throws -> String {
    try require(image, "Only raw images are supported")
    let dest = folder.appendingPathComponent("SDMedic-\(UUID().uuidString).img")
    try FileManager.default.copyItem(at: URL(fileURLWithPath: id), to: dest)
    try require(try Disk.file(dest).size == size, "Invalid copy")
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
    do {
      let hdi = "/usr/bin/hdiutil"
      let args = [
        "attach", "-nomount", "-noverify", "-noautofsck", "-readwrite", "-imagekey",
        "diskimage-class=CRawDiskImage", "-plist", dest.path,
      ]
      let data = try run(hdi, args)
      guard let start = data.range(of: Data("<?xml".utf8)),
        let response = try PropertyListSerialization.propertyList(
          from: Data(data[start.lowerBound...]), format: nil) as? Dict,
        let entries = response["system-entities"] as? [Dict]
      else { throw Failure("Attach failed") }
      let nodes = entries.compactMap { $0["dev-entry"] as? String }
      guard
        let whole = nodes.first(where: {
          $0.range(of: "^/dev/disk[0-9]+$", options: .regularExpression) != nil
        })
      else { throw Failure("Missing virtual disk") }
      let identifier = String(whole.dropFirst(5))
      func validateImage() throws {
        let d = try info(identifier)
        try require(
          d["BusProtocol"] as? String == "Disk Image"
            && d["VirtualOrPhysical"] as? String == "Virtual" && d["TotalSize"] as? Int == size,
          "Invalid virtual disk")
        let attached = try run(hdi, ["info", "-plist"])
        guard let begin = attached.range(of: Data("<?xml".utf8)),
          let all = try PropertyListSerialization.propertyList(
            from: Data(attached[begin.lowerBound...]), format: nil) as? Dict,
          let images = all["images"] as? [Dict]
        else { throw Failure("Unknown image") }
        try require(
          images.contains { item in
            guard let path = item["image-path"] as? String,
              let devs = item["system-entities"] as? [Dict]
            else { return false }
            return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
              == dest.resolvingSymlinksInPath().path
              && devs.contains { $0["dev-entry"] as? String == whole }
          }, "Image changed")
      }
      try validateImage()
      var detached = false
      defer {
        if !detached, (try? validateImage()) != nil { _ = try? run(hdi, ["detach", whole]) }
      }
      var log = ""
      for node in nodes
      where node == whole
        || node.range(of: "^" + whole + "s[0-9]+$", options: .regularExpression) != nil
      {
        let d = try info(node)
        guard d["ParentWholeDisk"] as? String == identifier,
          let fs = d["FilesystemType"] as? String, ["msdos", "exfat"].contains(fs)
        else { continue }
        for action in ["repairVolume", "verifyVolume"] {
          try validateImage()
          log += String(decoding: try run(diskutil, [action, node]), as: UTF8.self)
        }
      }
      try validateImage()
      try run(hdi, ["detach", whole])
      detached = true
      try require(!log.isEmpty, t("找不到 FAT 或 exFAT 卷", "No FAT or exFAT volume"))
      return dest.path + "\n" + log
    } catch { throw Failure(dest.path + "\n" + error.localizedDescription) }
  }
}
