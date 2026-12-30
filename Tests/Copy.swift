import Foundation

@main struct CopyTest {
  static func main() throws {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let d = try Disk.file(url)
    let result = Engine(d, .copyRepair).execute(url: url.deletingLastPathComponent())
    print(result.phase, result.notes.prefix(600))
    if !result.done { exit(1) }
  }
}
