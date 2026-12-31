import SwiftUI

struct SensorsView: View {
  @Environment(Monitor.self) private var model
  private var s: Snapshot { model.readings.snapshot(.sensors) }
  static let list = SensorDisplay.temperatures.map(\.metric)

  private func reading(_ display: SensorDisplay, sharedHighlight: Bool = false) -> some View {
    let item = model.readings.readout(display.key, latest: model.latest)
    return Line(display.metric, gauge: SensorGauge(reading: item, low: display.low, high: display.high),
      sharedHighlight: sharedHighlight)
  }

  @ViewBuilder private func sensor(_ display: SensorDisplay) -> some View {
    if !model.options.hidden.contains(display.id) { reading(display) }
  }
  @ViewBuilder private func batteryRow(_ metric: Metric, _ value: Double?) -> some View {
    if !model.options.hidden.contains(metric.id) {
      Line(
        metric, value.map { metric.unit.format($0) } ?? "–",
        portion: metric.unit == .percent ? (value ?? 0) / 100 : nil)
    }
  }

  var body: some View {
    #if DEBUG
      let _ = Sweep.count("SensorsView")
    #endif
    SectionTitle("Sensors")
    if model.showsFanControl {
      Line(.fans, model.fans.label(s)).padding(.bottom, 2)
    }
    Divider()
    let visible = SensorDisplay.temperatures.filter { !model.options.hidden.contains($0.id) }
    VStack(spacing: 0) {
      ForEach(visible) { reading($0, sharedHighlight: true) }
    }
    .background { TemperatureHighlight(rows: model.rows, ids: visible.map(\.id)) }
    .padding(.vertical, 5)
    Divider()
    sensor(.ssd).padding(.vertical, 5)
    let visibleFans = (0..<s.fanCount).filter { !model.options.hidden.contains("tF\($0)Ac") }
    if !visibleFans.isEmpty {
      Divider()
      VStack(spacing: 0) {
        ForEach(visibleFans, id: \.self) { index in
          sensor(.fan(index, in: s))
        }
      }.padding(.vertical, 5)
    }
    if s.battery.present && !model.options.hidden.isSuperset(of: ["tbattery", "battery", "batteryMaximum", "batteryCycles"]) {
      Divider()
      VStack(spacing: 0) {
        sensor(.battery)
        batteryRow(.charge, s.battery.charge)
        batteryRow(.maximumCapacity, s.battery.maximum)
        batteryRow(.cycleCount, s.battery.cycles)
      }.padding(.vertical, 5)
    }
    Divider()
    sensor(.power).padding(.vertical, 5)
    Divider()
    sensor(.voltage).padding(.vertical, 5)
    if s.battery.present && !model.options.hidden.contains(SensorDisplay.current.id) {
      Divider()
      sensor(.current).padding(.vertical, 5)
    }
  }
}

private struct FanProfileStyle: ButtonStyle {
  let selected: Bool
  let hovered: Bool
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    let shade = configuration.isPressed ? 0.24 : hovered && enabled ? 0.16 : selected ? 0.12 : 0.05
    configuration.label
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: FansView.rowHeight - 2, alignment: .leading)
      .background(.white.opacity(shade), in: .rect(cornerRadius: 8))
      // Visual separation belongs inside the hit area so adjacent rows meet.
      .padding(.vertical, 1)
      .contentShape(.interaction, Rectangle())
      .opacity(enabled ? 1 : 0.55)
  }
}

struct FansView: View {
  static let rowHeight: CGFloat = 32
  static let singlePanelSize = CGSize(width: 258, height: 356)
  static let panelSize = CGSize(width: 258, height: 400)
  @State private var hovered: Fans.Profile?
  @Environment(Monitor.self) private var model

  #if DEBUG
    @MainActor static var measuredSize: CGSize?
  #endif

  var body: some View {
    let control = model.fans
    // A fresh AppKit scroll view leaves dependency contexts behind on every visit.
    // Keep one refresh task and threshold observer across transitions to overflow.
    ViewThatFits(in: .vertical) {
      controls.fixedSize(horizontal: false, vertical: true)
        #if DEBUG
          .onGeometryChange(for: CGSize.self) { $0.size } action: { Self.measuredSize = $0 }
        #endif
      ScrollView { controls }.scrollBounceBehavior(.basedOnSize)
    }
    .contentShape(Rectangle())
    .onChange(of: control.threshold) {
      if control.profile == .rules { control.start() }
    }
    .task {
      while !Task.isCancelled {
        control.refresh()
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
      }
    }
  }

  @ViewBuilder private var controls: some View {
    @Bindable var control = model.fans
    let status = control.label(model.snapshot)
    let checked = control.checkedProfile(model.snapshot)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(control.single ? "Fan" : "Fans").font(.headline)
        Spacer()
        Text("Mode · \(status)").foregroundStyle(Color.aqua)
      }
      HStack {
        Text("Live RPM")
        Spacer()
        ForEach(control.single ? ["F0Ac"] : ["F0Ac", "F1Ac"], id: \.self) { key in
          let speed = model.snapshot.thermal[key].map { Format.number($0) } ?? "–"
          Text((control.single ? "" : key == "F0Ac" ? "L " : "R ") + speed).monospacedDigit()
        }
      }
      VStack(spacing: 0) {
        ForEach(Fans.Profile.allCases.filter { $0 != .custom }, id: \.self) { item in
          let selected = item == checked
          Button {
            model.hold()
            if item == .system { model.resetFans() } else { control.select(item) }
          } label: {
            HStack {
              Text(item.rawValue)
              Spacer()
              if item == .system && control.profile != .system {
                Text("Reset").font(.caption).foregroundStyle(Color.aqua)
              }
              if selected { Image(systemName: "checkmark").foregroundStyle(Color.aqua) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(FanProfileStyle(selected: selected, hovered: hovered == item))
          .onHover { inside in
            if inside {
              model.hold()
              hovered = item
            } else if hovered == item {
              hovered = nil
            }
          }
          .accessibilityAddTraits(selected ? .isSelected : [])
          .disabled(item != .system && (control.invalidHardware || !control.enabled || control.resetting || control.quitting))
        }
      }
      Group {
        slider(control.single ? "Fan" : "Left Fan", leftFan: true)
        if !control.single { slider("Right Fan", leftFan: false) }
      }.disabled(control.invalidHardware || !control.enabled || control.resetting || control.quitting)
      if control.profile == .rules {
        let unit = model.options.temperatureUnit
        let threshold = unit.format(control.threshold)
        Stepper("High at \(threshold)", value: $control.threshold, in: 45...80)
          .accessibilityLabel("High fan speed threshold").accessibilityValue(threshold)
        Text("Returns to Medium after a \(unit.formatDifference(5)) drop.").font(.caption)
      }
      if !control.enabled {
        Button(control.needsApproval ? "Open Login Items" : "Enable Fan Control…") {
          control.setup()
        }.buttonStyle(.borderedProminent)
        Text(
          "Approve Engine Control Room once in Login Items & Extensions to enable one-click presets."
        )
        .font(.caption).fixedSize(horizontal: false, vertical: true)
      }
      if control.profile == .system && !control.busy && status.lowercased().contains("manual")
        && control.message.isEmpty
      {
        Text("Manual mode detected. Check other fan controllers.").font(.caption)
      }
      if !control.message.isEmpty {
        Text(control.message).foregroundStyle(Color.aqua).font(.caption)
      }
      Text("Keep other controllers on System. Sleep, exit or thermal limits end all overrides.")
        .foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
    }.padding(12).frame(maxWidth: .infinity).font(.system(size: 12))
  }

  private func slider(_ name: String, leftFan: Bool) -> some View {
    let control = model.fans
    let value = Binding<Double>(
      get: {
        let pair = control.displayedTargets(model.snapshot)
        return leftFan ? pair.left : pair.right
      },
      set: { control.adjust(leftFan: leftFan, rpm: $0, snapshot: model.snapshot) })
    return VStack(spacing: 3) {
      HStack {
        Text(name)
        Spacer()
        Text("\(Int(value.wrappedValue)) RPM").monospacedDigit().foregroundStyle(Color.aqua)
      }
      Slider(
        value: value,
        in: control.range
      ) {
        Text(name)
      } onEditingChanged: { dragging in
        control.sliderEditing(dragging)
      }
      .labelsHidden().accessibilityValue("\(Int(value.wrappedValue)) RPM")
    }
  }
}

// One noninteractive backing layer follows the equal-height temperature rows.
// Native placement avoids a SwiftUI update for every crossed row.
private struct TemperatureHighlight: NSViewRepresentable {
  let rows: RowFeedback
  let ids: [String]

  func makeNSView(context: Context) -> Background { Background() }

  func updateNSView(_ view: Background, context: Context) {
    rows.temperatureHighlight = view
    view.ids = ids
    view.show(rows.highlightedID)
  }

  final class Background: NSView, TemperatureHighlighting {
    var ids = [String]()
    private var index: Int?
    private let marker = CALayer()
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      marker.cornerCurve = .continuous
      marker.cornerRadius = 6
      marker.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
      marker.isHidden = true
      layer?.addSublayer(marker)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ id: String?) {
      index = id.flatMap { ids.firstIndex(of: $0) }
      place()
    }

    override func layout() {
      super.layout()
      place()
    }

    private func place() {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      marker.isHidden = index == nil
      guard let index else { return }
      let height = bounds.height / CGFloat(ids.count)
      marker.frame = CGRect(x: 5, y: CGFloat(index) * height, width: max(0, bounds.width - 10), height: height)
    }
  }
}
