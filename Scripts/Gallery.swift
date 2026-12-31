import AppKit

let folder = URL(filePath: ".build/gallery-images")
for hero in [true, false] {
  let height = hero ? 760 : 650
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1440, pixelsHigh: height,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  let context = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.current = context
  context.imageInterpolation = .high
  let accent = hero ? NSColor.cyan : NSColor(red: 1, green: 0.7, blue: 0.98, alpha: 1)
  let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1440, height: height),
    xRadius: 44, yRadius: 44)
  bg.addClip()
  NSGradient(starting: NSColor(red: 0.035, green: 0.05, blue: 0.13, alpha: 1),
    ending: hero ? NSColor(red: 0.02, green: 0.44, blue: 0.56, alpha: 1)
      : NSColor(red: 0.48, green: 0.19, blue: 0.56, alpha: 1))!.draw(in: bg, angle: 20)
  for i in 0..<25 {
    let r = CGFloat(410 + 16 * i)
    let ring = NSBezierPath(ovalIn: NSRect(x: 1110-r, y: 480-r, width: 2*r, height: 2*r))
    accent.withAlphaComponent(0.14).setStroke()
    ring.stroke()
  }
  func label(_ text: String, _ y: CGFloat, _ size: CGFloat, _ color: NSColor = .white) {
    let font = NSFont.systemFont(ofSize: size, weight: size > 40 ? .bold : .medium)
    (text as NSString).draw(at: NSPoint(x: 76, y: y),
      withAttributes: [.font: font, .foregroundColor: color])
  }
  func panel(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
    let image = NSImage(contentsOf: folder.appending(path: name + ".png"))!
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 40
    shadow.shadowOffset = NSSize(width: -6, height: -18)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    shadow.set()
    let frame = NSRect(x: x, y: y, width: width, height: width * image.size.height / image.size.width)
    NSColor(red: 0.055, green: 0.105, blue: 0.19, alpha: 1).setFill()
    NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: 20, yRadius: 20).fill()
    NSGraphicsContext.restoreGraphicsState()
    image.draw(in: frame)
  }
  if hero {
    NSImage(contentsOfFile: "Resources/ECR.icns")!.draw(in: NSRect(x: 63, y: 506, width: 164, height: 164))
    label("Engine", 390, 82)
    label("Control Room", 298, 82)
    label("Network, memory and sensors", 203, 32)
    label("in your Mac’s menu bar.", 158, 32)
    label("APPLE SILICON    /    macOS 26+", 77, 21, accent)
    panel("Sensors", 1105, 91, 273)
    panel("Memory", 886, 148, 280)
    panel("Network", 661, 66, 320)
  } else {
    label("ECR    /    SETTINGS", 505, 23, accent)
    label("Make it yours", 375, 72)
    label("Choose a tint, tune transparency", 294, 30)
    label("and pick your menu bar readings.", 252, 30)
    label("Fan controls are optional.", 145, 28, accent)
    panel("Settings", 694, 62, 320)
    panel("Fans", 1052, 100, 300)
  }
  NSGraphicsContext.current = nil
  try rep.representation(using: .png, properties: [:])!.write(
    to: folder.appending(path: hero ? "Overview.png" : "Controls.png"))
}
