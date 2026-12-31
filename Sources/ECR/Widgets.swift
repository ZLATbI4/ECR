import SwiftUI

extension Color {
  static let plot = Color(red: 0.052, green: 0.061, blue: 0.084)
  static let aqua = Color(red: 0.25, green: 0.815, blue: 0.986)
  static let heading = Color(red: 0.08, green: 0.67, blue: 1)
  static let fire = Color(red: 1, green: 0.26, blue: 0.25)
  static let violet = Color(red: 0.56, green: 0.32, blue: 0.82)
}

struct SectionTitle: View {
  var label: String
  init(_ title: String) { label = title }
  var body: some View {
    Text(label).font(.system(size: 12, weight: .bold))
      .foregroundStyle(.white).accessibilityAddTraits(.isHeader)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 12).padding(.vertical, 5)
  }
}

struct Strip: View {
  var values: [(Double, Color)]
  init(_ portion: Double, color: Color = .aqua) { values = [(portion, color)] }
  init(values: [(Double, Color)]) { self.values = values }
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("Strip")
    #endif
    Canvas { ctx, size in
      var x = 0.0
      for (portion, color) in values {
        let w = size.width * min(1, max(0, portion))
        ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)), with: .color(color))
        x += w
      }
    }.frame(height: 9).background(.white.opacity(0.12), in: Capsule()).clipShape(Capsule())
  }
}

private struct LineBackground: View {
  let light: RowLight
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("LineBackground")
    #endif
    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(light.lit ? 0.14 : 0))
      .padding(.horizontal, 5)
  }
}

struct SensorGauge {
  let reading: SensorReadout
  let low: Double
  let high: Double
}

// Keep button identity, hover routing and accessibility independent of live values.
private struct SensorValue: View {
  @Environment(Monitor.self) private var model
  let metric: Metric
  let gauge: SensorGauge

  var body: some View {
    let number = gauge.reading.value
    let value = number.map { metric.unit.format($0, temperature: model.options.temperatureUnit) } ?? "–"
    let portion = ((number ?? gauge.low) - gauge.low) / max(1, gauge.high - gauge.low)
    LineValue(value: value, portion: portion, stale: gauge.reading.stale, cycles: false)
  }
}

private struct LineValue: View {
  let value: String
  let portion: Double?
  let stale: Bool
  let cycles: Bool

  var body: some View {
    Text(value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
      .fontWeight(.semibold).layoutPriority(1).foregroundStyle(
        .white.opacity(stale ? 0.48 : 0.93))
    if let portion {
      Strip(portion).frame(width: 50).opacity(stale ? 0.4 : 1)
    } else if cycles {
      Color.clear.frame(width: 50, height: 1)
    }
  }
}

// Subscribe at the hint and value, keeping the button and tracking area stable.
private struct ReadingHint: ViewModifier {
  let readout: SensorReadout?
  func body(content: Content) -> some View {
    content.accessibilityHint(readout?.stale == true ? "Core asleep. Last reading." : "Show history")
  }
}

struct Line: View {
  private var source: HoverSource { dot == nil ? .line : .breakdown }
  @Environment(Monitor.self) private var model
  let metric: Metric
  private enum Content {
    case fixed(String, Double?)
    case live(SensorGauge)
  }
  private let content: Content
  private var sharedHighlight = false
  private let dot: Color?
  private var readout: SensorReadout? {
    if case .live(let gauge) = content { return gauge.reading }
    return nil
  }

  init(_ metric: Metric, gauge: SensorGauge, sharedHighlight: Bool = false) {
    self.sharedHighlight = sharedHighlight
    self.metric = metric
    self.content = .live(gauge)
    self.dot = nil
  }

  init(
    _ metric: Metric, _ value: String, portion: Double? = nil, dot: Color? = nil
  ) {
    self.metric = metric
    self.content = .fixed(value, portion)
    self.dot = dot
  }
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("Line")
    #endif
    Button {
      model.hoverRow(metric, true, source: source, instant: true)
    } label: {
      HStack(spacing: 5) {
        if let dot {
          RoundedRectangle(cornerRadius: 2).fill(dot.gradient).frame(width: 9, height: 9)
        }
        Text(metric == .fans && model.fans.single ? "Fan" : metric.title).lineLimit(1).minimumScaleFactor(0.85)
        Spacer(minLength: 1)
        switch content {
        case .live(let gauge):
          SensorValue(metric: metric, gauge: gauge)
        case .fixed(let value, let portion):
          LineValue(value: value, portion: portion, stale: false, cycles: metric.unit == .cycles)
        }
      }
      .frame(height: metric == .fans ? 25 : 15)
      .padding(.horizontal, 12)
      .contentShape(Rectangle())
      .background {
        if !sharedHighlight { LineBackground(light: model.rows.light(metric, source)) }
      }
    }
    .buttonStyle(.plain)
    .onHover { active in model.hoverRow(metric, active, source: source) }
    .modifier(ReadingHint(readout: readout))
  }
}

struct TaskList: View {
  let tasks: [TaskUsage]
  let module: Module
  var body: some View {
    SectionTitle("Processes")
    VStack(spacing: 0) {
      if module == .network {
        HStack(spacing: 4) {
          Spacer()
          Text("↑").frame(width: 69, alignment: .trailing)
          Text("↓").frame(width: 69, alignment: .trailing)
        }.fontWeight(.bold)
      }
      if tasks.isEmpty {
        Text("Measuring…").foregroundStyle(.secondary)
          .frame(maxWidth: .infinity).frame(height: 75)
      }
      ForEach(tasks.prefix(5)) { task in
        HStack(spacing: 4) {
          ProcessIcon(task: task)
          Text(task.name).lineLimit(1).truncationMode(.tail)
          Spacer(minLength: 1)
          Group {
            if module == .memory {
              Text(Format.bytes(task.memory))
            } else {
              Text(Format.bytes(task.io.outgoing, speed: true, compact: true))
                .frame(width: 69, alignment: .trailing)
              Text(Format.bytes(task.io.incoming, speed: true, compact: true))
                .frame(width: 69, alignment: .trailing)
            }
          }.font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.93)).lineLimit(1)
            .minimumScaleFactor(0.75).layoutPriority(1)
        }.frame(height: 15).help(task.id)
      }
    }.padding(.horizontal, 12).padding(.bottom, 7)
  }
}

private struct ProcessIcon: View {
  let task: TaskUsage
  @State private var icon: NSImage?
  var body: some View {
    Group {
      if let icon {
        Image(nsImage: icon).resizable()
      } else {
        Image(systemName: "terminal.fill").resizable().foregroundStyle(.secondary)
      }
    }
    .frame(width: 12, height: 12)
    .task(id: task.id) {
      guard let pid = Int32(task.id.split(separator: ".").last ?? "") else { return }
      icon = NSRunningApplication(processIdentifier: pid)?.icon
    }
  }
}
