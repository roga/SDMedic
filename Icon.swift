import AppKit

let fm = FileManager.default
let folder = URL(fileURLWithPath: "build/AppIcon.iconset")
try fm.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(n) / 100, y: CGFloat(n) / 100)
    NSGradient(
      starting: NSColor(red: 0.01, green: 0.30, blue: 0.29, alpha: 1),
      ending: NSColor(red: 0.06, green: 0.72, blue: 0.59, alpha: 1))!.draw(
        in: NSBezierPath(
          roundedRect: NSRect(x: 8, y: 8, width: 84, height: 84), xRadius: 19, yRadius: 19),
        angle: 75)
    NSColor.white.set()
    let p = NSBezierPath()
    p.move(to: .init(x: 29, y: 24))
    for (x, y) in [(71, 24), (71, 76), (42, 76), (29, 63)] { p.line(to: .init(x: x, y: y)) }
    p.close()
    p.lineWidth = 4
    p.lineJoinStyle = .round
    p.stroke()
    NSRect(x: 46, y: 35, width: 8, height: 26).fill()
    NSRect(x: 37, y: 44, width: 26, height: 8).fill()
    NSGraphicsContext.current = nil
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent("icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png")
    )
  }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", folder.path, "-o", CommandLine.arguments[1]]
try p.run()
p.waitUntilExit()
exit(p.terminationStatus)
