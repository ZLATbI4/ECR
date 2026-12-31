import SwiftUI

enum PanelTint: String, CaseIterable, Codable {
  case graphite, ocean, mint, iris, amber

  var color: Color {
    switch self {
    case .graphite: .gray
    case .ocean: .blue
    case .mint: .mint
    case .iris: .purple
    case .amber: .orange
    }
  }
}

struct PanelGlass: ViewModifier {
  static let cornerRadius: CGFloat = 20
  @Environment(Monitor.self) private var model
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    let tint = model.options.panelTint.color
    let transparency = reduceTransparency || contrast == .increased ? 0 : model.options.transparency
    content
      .background {
        // Only the backing fades. Keep the readings and hit targets fully opaque.
        ZStack {
          if transparency > 0 {
            Color.clear.glassEffect(.regular.tint(tint.opacity(0.22)), in: shape)
          }
          shape.fill(Color.plot.opacity(1 - transparency * 0.78))
          shape.fill(tint.opacity(0.15).gradient)
        }
        .allowsHitTesting(false)
      }
      .overlay {
        shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.75).allowsHitTesting(false)
      }
      .clipShape(shape)
      .preferredColorScheme(.dark)
  }
}

struct PanelActionStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 12).frame(minHeight: 24)
      .background(.white.opacity(configuration.isPressed ? 0.22 : 0.09), in: Capsule())
      .glassEffect(.regular.interactive(), in: .capsule)
      .contentShape(Capsule())
  }
}
