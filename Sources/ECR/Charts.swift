import SwiftUI

// A plot draws up to 18 fixed-size white labels. Keep only the current
// chart's working set and resolve again when its rendering environment changes.
private final class AxisLabels {
  private var labels = [String: GraphicsContext.ResolvedText]()
  private var timeZone: TimeZone?
  var timeAxis = ChartTimeAxis()
  private var scale: CGFloat = 0
  private var locale: Locale?
  private var direction: LayoutDirection?
  private var weight: LegibilityWeight?

  func prepare(_ env: EnvironmentValues) {
    guard timeZone != env.timeZone || scale != env.displayScale || locale != env.locale ||
      direction != env.layoutDirection || weight != env.legibilityWeight else { return }
    labels.removeAll(keepingCapacity: true)
    timeZone = env.timeZone
    timeAxis = ChartTimeAxis()
    scale = env.displayScale
    locale = env.locale
    direction = env.layoutDirection
    weight = env.legibilityWeight
  }

  func resolve(_ label: String, in context: GraphicsContext) -> GraphicsContext.ResolvedText {
    if let hit = labels[label] { return hit }
    if labels.count >= 36 { labels.removeAll(keepingCapacity: true) }
    let result = context.resolve(Text(verbatim: label).font(.system(size: 10)).foregroundStyle(.white.opacity(0.65)))
    labels[label] = result
    return result
  }
}

struct DetailChart: View {
  @State private var axis = AxisLabels()
  @Environment(Monitor.self) private var model
  let metric: Metric
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("DetailChart")
    #endif
    let period = model.period
    let snapshot = model.readings.detail
    let end = snapshot.date
    let lines = ChartSeries.layers(model.history.series(period, now: end),
      metric: metric, totalBytes: snapshot.memory.total)
    let points = lines[0]
    let temperature = model.options.temperatureUnit
    let span = period.seconds
    // A one-cycle change should be visible even on a battery with hundreds of cycles.
    let floorValue = metric.unit == .cycles ? max(0, (points.lazy.map(\.1).min() ?? 0) - 1) : 0
    let top: Double =
      switch metric.unit {
      case .percent: 100
      case .cycles: floorValue + 4 * ceil(((points.lazy.map(\.1).max() ?? 0) - floorValue + 1) / 4)
      default: max(1, (points.lazy.map(\.1).max() ?? 1) * 1.12)
      }
    VStack(spacing: 12) {
      HStack(spacing: 5) {
        PeriodPicker()
        Spacer()
        if model.current == .sensors {
          Button("Hide This Sensor") {
            model.options.hidden.insert(metric.id)
            model.setHover(nil, instant: true)
          }.buttonStyle(PeriodButton(active: false))
        }
      }
      GeometryReader { geom in
        let w = max(10, geom.size.width - 74)
        let h = max(10, geom.size.height - 30)
        let left = CGFloat(62)
        let x: (Date) -> CGFloat = { left + w * (1 + $0.timeIntervalSince(end) / span) }
        let y: (Double) -> CGFloat = { 4 + h * (1 - ($0 - floorValue) / (top - floorValue)) }
        let ticks = w >= 450 ? (period == .hour ? 12 : 8) : 5
        let cache = axis
        Canvas { ctx, _ in
          cache.prepare(ctx.environment)
          for i in 0...4 {
            let value = floorValue + (top - floorValue) * Double(i) / 4
            let row = y(value)
            ctx.fill(
              Path(CGRect(x: left, y: row, width: w, height: 1)), with: .color(.white.opacity(0.09))
            )
            let label = metric.unit.format(value, temperature: temperature, precise: metric.unit != .percent)
            ctx.draw(
              cache.resolve(label, in: ctx),
              at: CGPoint(x: left - 6, y: row), anchor: .trailing)
          }
          let times = cache.timeAxis.times(end: end, period: period, ticks: ticks)
          for i in 0...ticks {
            let date = end.addingTimeInterval(-span * Double(i) / Double(ticks))
            let col = x(date)
            ctx.fill(
              Path(CGRect(x: col, y: 4, width: 1, height: h + 7)),
              with: .color(.white.opacity(0.08)))
            ctx.draw(
              cache.resolve(times[i], in: ctx),
              at: CGPoint(x: i == 0 ? col - 6 : col, y: h + 19))
          }
          for (index, series) in lines.enumerated() {
            let color: Color = lines.count == 1 || index == 2 ? .aqua : index == 0 ? .violet : .fire
            var segment = Path()
            var first: CGPoint?
            var last: CGPoint?
            func flush() {
              guard let first, let last else { return }
              var area = segment
              area.addLine(to: CGPoint(x: last.x, y: h + 4))
              area.addLine(to: CGPoint(x: first.x, y: h + 4))
              area.closeSubpath()
              ctx.fill(
                area,
                with: .color(
                  lines.count > 1
                    ? color.mix(with: Color.plot, by: 0.47) : Color.heading.opacity(0.36)))
              ctx.stroke(segment, with: .color(color), lineWidth: 1)
              if first == last {
                ctx.fill(
                  Path(ellipseIn: CGRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4)),
                  with: .color(.aqua))
              }
            }
            ChartSeries.vertices(series, period: period) { date, value, startsSegment in
              let p = CGPoint(x: x(date), y: y(value))
              if startsSegment {
                if first != nil {
                  flush()
                  segment = Path()
                }
                first = p
                segment.move(to: p)
              } else {
                segment.addLine(to: p)
              }
              last = p
            }
            flush()
          }
        }
        .accessibilityLabel(metric.title)
        if points.isEmpty {
          Text("Collecting samples…").foregroundStyle(.secondary).position(
            x: left + w / 2, y: h / 2)
        }
        ChartCursor(points: points, metric: metric, temperature: temperature, width: geom.size.width,
          h: h, x: x, y: y)
      }
      HStack {
        Text(metric.title).fontWeight(.semibold)
        Spacer()
        if let n = points.last?.1 {
          Text(metric.unit.format(n, temperature: temperature, precise: true)).foregroundStyle(Color.aqua)
        }
      }.font(.system(size: 12))
    }.padding(16)
  }
}

private struct PeriodPicker: View {
  @Environment(Monitor.self) private var model

  var body: some View {
    ForEach(Period.allCases) { period in
      Button(period.rawValue) { model.period = period }
        .buttonStyle(PeriodButton(active: model.period == period))
    }
  }
}

private struct PeriodButton: ButtonStyle {
  let active: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 12, weight: .medium))
      .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 21)
      .background(
        (active ? Color.blue : .white.opacity(0.12)).gradient, in: Capsule()
      )
      .opacity(configuration.isPressed ? 0.65 : 1)
  }
}

struct RatePlot: View {
  @Environment(Monitor.self) private var model
  let up: Metric
  let down: Metric
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("RatePlot")
    #endif
    let sessionPeak = model.history.peaks[model.options.interface] ?? Pair()
    let date = model.readings.snapshot(.network).date
    let rates = ChartSeries.rates(model.history, at: date, up: up.id, down: down.id)
    VStack(spacing: 1) {
      trace(rates.up, reverse: true, color: .fire, metric: up)
      Divider()
      trace(rates.down, reverse: false, color: .aqua, metric: down)
      HStack(spacing: 7) {
        peak("Peak ↑", sessionPeak.outgoing, .fire)
        peak("Peak ↓", sessionPeak.incoming, .aqua)
      }.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
        .padding(5)
    }.background(Color.plot.opacity(0.6)).clipShape(.rect(cornerRadius: 9))
  }

  private func peak(_ label: String, _ value: Double, _ color: Color) -> some View {
    HStack(spacing: 3) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
      Text(label).fixedSize()
      Spacer(minLength: 0)
      Text(Format.bytes(value, compact: true))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
    }.frame(maxWidth: .infinity)
  }

  private func trace(_ values: [Double], reverse: Bool, color: Color, metric: Metric) -> some View {
    Canvas { ctx, size in
      let base = reverse ? size.height : 0
      let peak = max(values.max() ?? 0, 1)
      var path = Path()
      path.move(to: CGPoint(x: 0, y: base))
      for (i, v) in values.enumerated() {
        let capacity = History.ratePlotCapacity
        let x = size.width * Double(capacity - values.count + i) / Double(capacity - 1)
        path.addLine(to: CGPoint(x: x, y: base + (reverse ? -1 : 1) * size.height * v / peak))
      }
      path.addLine(to: CGPoint(x: size.width, y: base))
      ctx.stroke(path, with: .color(color), lineWidth: 1)
      ctx.fill(path, with: .color(color.opacity(0.35)))
    }.frame(height: 35).contentShape(Rectangle()).onHover { model.hoverRow(metric, $0, source: .trace) }
  }
}

// Cursor motion only updates the overlay. The history layers and Canvas stay intact.
private struct ChartCursor: View {
  let points: [(Date, Double)]
  let metric: Metric
  let temperature: TemperatureUnit
  let width: CGFloat
  let h: CGFloat
  let x: (Date) -> CGFloat
  let y: (Double) -> CGFloat
  @State private var pointer = ChartPointer()
  var body: some View {
    ZStack {
      Color.clear
        .contentShape(Rectangle())
        .onContinuousHover { phase in
          switch phase {
          case .active(let p): pointer.move(to: p.x, in: points, x: x)
          case .ended: pointer.move(to: nil, in: points, x: x)
          }
        }

      if let point = pointer.selected(in: points, x: x) {
        let px = x(point.0)
        let py = y(point.1)
        Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: h).position(
          x: px, y: 4 + h / 2
        ).allowsHitTesting(false)
        Rectangle().fill(.white).frame(width: 7, height: 7).position(x: px, y: py)
          .allowsHitTesting(false)
        VStack(spacing: 3) {
          Text(point.0, format: .dateTime.day().month().year())
          Text(
            point.0,
            format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(
              .twoDigits))
          Text(metric.unit.format(point.1, temperature: temperature, precise: true)).padding(.top, 5)
        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(.black.opacity(0.7))
          .frame(width: 145, height: 77).background(
            .white.opacity(0.96), in: .rect(cornerRadius: 5)
          )
          .position(x: max(74, min(px, width - 74)), y: py > 98 ? py - 55 : py + 55)
          .allowsHitTesting(false)
      }

    }
  }
}
