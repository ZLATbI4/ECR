import AppKit

let folder = URL(filePath: ".build/ECR.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for edge in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let n = edge * factor
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    gc.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 76, y: 76, width: 872, height: 872), xRadius: 200, yRadius: 200)
    let blue = NSColor(srgbRed: 0.08, green: 0.23, blue: 0.39, alpha: 1)
    let dark = NSColor(srgbRed: 0.03, green: 0.055, blue: 0.13, alpha: 1)
    NSGradient(starting: blue, ending: dark)!.draw(in: bg, angle: -70)
    NSColor.white.withAlphaComponent(0.18).setStroke()
    bg.lineWidth = 8
    bg.stroke()
    let center = NSPoint(x: 512, y: 465)
    func point(_ degrees: CGFloat, _ radius: CGFloat) -> NSPoint {
      let a = degrees * .pi / 180
      return NSPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
    }
    func arc(_ start: CGFloat, _ end: CGFloat, _ color: NSColor) {
      let ring = NSBezierPath()
      ring.appendArc(withCenter: center, radius: 316, startAngle: start, endAngle: end)
      ring.lineWidth = n <= 32 ? 95 : 79
      ring.lineCapStyle = .round
      color.setStroke()
      ring.stroke()
    }
    arc(156, 210, NSColor(red: 0.17, green: 0.49, blue: 1, alpha: 1))
    arc(85, 134, NSColor(red: 0.15, green: 0.87, blue: 1, alpha: 1))
    arc(-30, 63, NSColor(red: 0.35, green: 1, blue: 0.79, alpha: 1))
    if n >= 64 {
      for angle in stride(from: -30, through: 210, by: 15) {
        let tick = NSBezierPath()
        tick.move(to: point(CGFloat(angle), 236))
        tick.line(to: point(CGFloat(angle), angle % 60 == 30 || angle == -30 ? 192 : 217))
        tick.lineWidth = 11
        NSColor.white.withAlphaComponent(0.52).setStroke()
        tick.stroke()
      }
    }
    let needle = NSBezierPath()
    needle.move(to: point(142, 71))
    needle.line(to: point(52, 302))
    needle.line(to: point(-38, 71))
    needle.close()
    NSColor.white.setFill()
    needle.fill()
    NSBezierPath(ovalIn: NSRect(x: 436, y: 389, width: 152, height: 152)).fill()
    dark.setFill()
    NSBezierPath(ovalIn: NSRect(x: 478, y: 431, width: 68, height: 68)).fill()
    gc.flushGraphics()
    NSGraphicsContext.current = nil
    let suffix = factor == 2 ? "@2x" : ""
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appending(path: "icon_\(edge)x\(edge)\(suffix).png"))
  }
}
