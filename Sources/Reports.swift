import AppKit
import SQLite3

final class History {
  var db: OpaquePointer?
  init(_ path: String) throws {
    try require(sqlite3_open(path, &db) == SQLITE_OK, "SQLite open failed")
    try require(
      sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS reports (data TEXT NOT NULL)", nil, nil, nil)
        == SQLITE_OK, "SQLite schema error")
  }
  deinit { sqlite3_close(db) }
  func add(_ row: ResultRow) throws {
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    let data = try JSONEncoder().encode(row)
    try require(
      sqlite3_prepare_v2(db, "INSERT INTO reports VALUES (?)", -1, &stmt, nil) == SQLITE_OK,
      "SQLite insert failed")
    let result = data.withUnsafeBytes { buf -> Int32 in
      sqlite3_bind_text(
        stmt, 1, buf.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(data.count), nil)
      return sqlite3_step(stmt)
    }
    try require(result == SQLITE_DONE, "SQLite save failed")
  }
  func rows() throws -> [ResultRow] {
    var stmt: OpaquePointer?
    var list = [ResultRow]()
    defer { sqlite3_finalize(stmt) }
    try require(
      sqlite3_prepare_v2(
        db, "SELECT data FROM reports ORDER BY rowid DESC LIMIT 500", -1, &stmt, nil) == SQLITE_OK,
      "SQLite query failed")
    while sqlite3_step(stmt) == SQLITE_ROW, let p = sqlite3_column_text(stmt, 0) {
      list.append(
        try JSONDecoder().decode(
          ResultRow.self, from: Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, 0)))))
    }
    return list
  }
}
func rate(_ n: Double) -> String { n > 0 ? String(format: "%.1f", n) : "—" }
extension ResultRow {
  var summary: String {
    """
    SDMedic   /   1.1.1
    \(name)     \(date.formatted())
    \(job.title)    \(phase)    \(status)     \(Int(progress*100))%
    \(String(format:"%.2f s",elapsed))

    \(t("循序讀取 / 寫入","Sequential R / W"))     \(rate(read)) / \(rate(write)) MB/s
    \(t("隨機讀取 / 寫入","Random R / W"))     \(rate(randomRead)) / \(rate(randomWrite)) MB/s
    \(t("比對一致","Matched"))     \(bytes(verified))
    \(t("慢速區塊","Slow blocks"))     \(slow)
    \(t("重試次數","Retries"))     \(retries)
    \(t("不一致區塊","Mismatches"))     \(mismatches)
    \(t("錯誤數","Errors"))     \(faults.count)
    \(t("前 32 筆錯誤位置（位元組）","First 32 error offsets (bytes)"))     \(Array(faults.prefix(32)))
    \(notes.prefix(1600))

    \(t("結果僅反映本次作業。出現讀取錯誤請先救援，勿直接修復。","This run only. Rescue unreadable media before repair."))
    """
  }
  func export(_ url: URL) throws {
    switch url.pathExtension.lowercased() {
    case "json":
      let e = JSONEncoder()
      e.outputFormatting = [.prettyPrinted, .sortedKeys]
      e.dateEncodingStrategy = .iso8601
      try e.encode(self).write(to: url, options: .atomic)
    case "html":
      let s = summary.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
        of: "<", with: "&lt;"
      ).replacingOccurrences(of: ">", with: "&gt;")
      try
        "<meta charset=utf-8><title>SDMedic</title><pre style='white-space:pre-wrap;font:16px/1.8 system-ui;color:#174240;margin:5%'>\(s)</pre>"
        .write(to: url, atomically: true, encoding: .utf8)
    default:
      let pdf = NSMutableData()
      var rect = CGRect(x: 0, y: 0, width: 595, height: 842)
      guard let consumer = CGDataConsumer(data: pdf),
        let ctx = CGContext(consumer: consumer, mediaBox: &rect, nil)
      else { throw Failure("PDF error") }
      let attr = NSAttributedString(
        string: summary, attributes: [.font: NSFont.systemFont(ofSize: 13)])
      let framesetter = CTFramesetterCreateWithAttributedString(attr)
      var start = 0
      while start < attr.length {
        ctx.beginPDFPage(nil)
        let frame = CTFramesetterCreateFrame(
          framesetter, CFRange(location: start, length: 0),
          CGPath(rect: rect.insetBy(dx: 40, dy: 48), transform: nil), nil)
        CTFrameDraw(frame, ctx)
        let n = CTFrameGetVisibleStringRange(frame).length
        try require(n > 0, "PDF layout error")
        start += n
        ctx.endPDFPage()
      }
      ctx.closePDF()
      try (pdf as Data).write(to: url, options: .atomic)
    }
  }
}
