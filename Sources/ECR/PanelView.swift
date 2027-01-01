import SwiftUI

struct PanelView: View {
  @Environment(Monitor.self) private var model
  let module: Module
  let settings: Bool
  #if DEBUG
    @MainActor static var measuredSize: CGSize?
  #endif

  private var content: some View {
    VStack(alignment: .leading, spacing: 0) {
      switch module {
      case .memory: MemoryView()
      case .network: NetworkView()
      case .sensors: SensorsView()
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    VStack(spacing: 0) {
      Group {
        if settings {
          ScrollView {
            VStack(alignment: .leading, spacing: 0) { Preferences() }
              .frame(maxWidth: .infinity, alignment: .leading)
          }.scrollBounceBehavior(.basedOnSize)
        } else {
          ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
              #if DEBUG
                .onGeometryChange(for: CGSize.self) { $0.size } action: { Self.measuredSize = $0 }
              #endif
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
          }.frame(maxHeight: .infinity, alignment: .top)
        }
      }
      .padding(.top, 4)
      if !settings {
        HStack {
          Button {
            open("com.apple.ActivityMonitor")
          } label: {
            Image(systemName: "waveform.path.ecg")
          }.help("Activity Monitor")
          Spacer()
          if model.showsFanControl {
            Button {
              model.navigate?(.sensors, false)
              model.setHover(.fans, instant: true)
            } label: {
              Image(systemName: "fan")
            }.help("Fan control")
            Spacer()
          }
          Button {
            open("com.apple.Terminal")
          } label: {
            Image(systemName: "terminal")
          }.help("Terminal")
          Spacer()
          Menu {
            ForEach(Array(Module.allCases.enumerated()), id: \.element) { index, item in
              Button(item.rawValue) { model.navigate?(item, false) }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Divider()
            Button("Quit Engine Control Room") { NSApp.terminate(nil) }
          } label: {
            Image(systemName: "square.grid.2x2")
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("All modules")
          Spacer()
          Button {
            model.navigate?(module, true)
          } label: {
            Image(systemName: "gearshape.fill")
              .overlay(alignment: .topTrailing) {
                if model.updates.available != nil {
                  Circle().fill(.cyan).frame(width: 7, height: 7).offset(x: 3, y: -2)
                }
              }
          }.accessibilityLabel(model.updates.available == nil ? "Settings" : "Settings, update available")
            .help("Settings")
        }.font(.system(size: 15, weight: .medium)).buttonStyle(.plain).padding(.horizontal, 20)
          .frame(height: 32)
          .background(.white.opacity(0.07), in: Capsule())
          .glassEffect(.regular, in: .capsule)
          .padding(.horizontal, 10).padding(.vertical, 7)
      }
    }
    .font(.system(size: settings ? 12 : 11.5))
    .foregroundStyle(.white.opacity(0.9))
    .modifier(PanelGlass())
  }
  private func open(_ id: String) {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
      model.dismiss?()
      NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
  }
}
