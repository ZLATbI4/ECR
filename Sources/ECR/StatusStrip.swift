import AppKit

@MainActor
struct StatusStrip {
  struct Item: Equatable {
    let module: Module
    let rect: CGRect
    let labels: [String]
    var lastKnown = false
  }
  var items: [Item] = []
  var width: CGFloat = 0

  init(_ model: Monitor) {
    let s = model.snapshot
    func append(_ module: Module, _ w: CGFloat, _ labels: @autoclosure () -> [String], lastKnown: Bool = false) {
      guard model.options.enabled.contains(module) else { return }
      if width > 0 { width += 6 }
      items.append(
        Item(module: module, rect: CGRect(x: width, y: 0, width: w, height: 20), labels: labels(),
          lastKnown: lastKnown))
      width += w
    }
    if model.options.combined {
      items = [
        Item(module: .sensors, rect: CGRect(x: 0, y: 0, width: 18, height: 20), labels: ["◉"])
      ]
      width = 18
      return
    }
    let rate = model.rate
    append(
      .network, 54,
      [
        Format.bytes(rate.outgoing, speed: true, compact: true),
        Format.bytes(rate.incoming, speed: true, compact: true),
      ])
    append(.memory, 59, [Format.gb(s.memory.used), Format.gb(s.memory.free)])
    let key = model.selectedSensor
    // Preserve the last Celsius value for display only. RPM must stay live.
    let fan = key.hasPrefix("F")
    let current = s.thermal[key]
    let value = current ?? (fan ? nil : model.latest[key])
    append(.sensors, 42, [
      value.map { fan ? Format.number($0) : model.options.temperatureUnit.format($0) } ?? "–"
    ], lastKnown: current == nil && value != nil)
  }

  func image(for item: Item) -> NSImage {
    let single = StatusStrip(
      items: [
        Item(
          module: item.module, rect: CGRect(origin: .zero, size: item.rect.size),
          labels: item.labels)
      ], width: item.rect.width)
    return single.image
  }
  private init(items: [Item], width: CGFloat) {
    self.items = items
    self.width = width
  }
  var image: NSImage {
    let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { [items] _ in
      func text(
        _ value: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat,
        align: NSTextAlignment
      ) {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
          .font: font, .foregroundColor: NSColor.black,
        ]
        let label = value as NSString
        let bounds = label.size(withAttributes: attributes)
        let scale = min(1, width / max(1, bounds.width))
        let offset =
          align == .left ? 0 : (width - bounds.width * scale) / (align == .center ? 2 : 1)
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext.current?.cgContext
        ctx?.translateBy(x: x + offset, y: y)
        ctx?.scaleBy(x: scale, y: 1)
        label.draw(at: NSPoint(x: 0, y: -bounds.height / 2), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
      }
      for item in items {
        let x = item.rect.minX
        let w = item.rect.width
        for (i, label) in item.labels.enumerated() {
          let y: CGFloat = i == 0 ? 14.5 : 5.5
          if item.labels.count == 1 {
            text(label, x: x, y: 10, width: w, size: 13, align: .center)
          } else if item.module == .network {
            text(label, x: x, y: y, width: w - 9, size: 9, align: .right)
            text(i == 0 ? "↗" : "↙", x: x + w - 8, y: y, width: 8, size: 9, align: .right)
          } else {
            text(i == 0 ? "U:" : "F:", x: x, y: y, width: 11, size: 9, align: .left)
            text(label, x: x + 11, y: y, width: w - 11, size: 9, align: .right)
          }
        }
      }
      return true
    }
    image.isTemplate = true
    return image
  }
}
