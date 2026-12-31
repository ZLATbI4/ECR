import Foundation

// Projections own only numeric points. No slices survive the chart update.
enum ChartSeries {
  static func layers(_ history: ArraySlice<Point>, metric: Metric, totalBytes: Double) -> [[(Date, Double)]] {
    if metric.id == "used" {
      let factor = 100 / max(1, totalBytes)
      let wiredField = SampleValues.Field("wired")
      let activeField = SampleValues.Field("active")
      let compressedField = SampleValues.Field("compressed")
      var total = [(Date, Double)]()
      var active = [(Date, Double)]()
      var wired = [(Date, Double)]()
      total.reserveCapacity(history.count)
      active.reserveCapacity(history.count)
      wired.reserveCapacity(history.count)
      for p in history {
        guard let w = p.values[wiredField] else { continue }
        let a = w + (p.values[activeField] ?? 0)
        wired.append((p.time, w * factor))
        active.append((p.time, a * factor))
        total.append((p.time, (a + (p.values[compressedField] ?? 0)) * factor))
      }
      return [total, active, wired]
    }
    let field = SampleValues.Field(metric.id)
    var points = [(Date, Double)]()
    points.reserveCapacity(history.count)
    for p in history {
      if let value = p.values[field] { points.append((p.time, value)) }
    }
    return [points]
  }

  // Draw only the endpoints of each horizontal run. The cursor and the
  // history still use every sample, including both sides of a gap.
  static func vertices(_ series: [(Date, Double)], period: Period,
                       emit: (Date, Double, Bool) -> Void) {
    let gap: Double =
      switch period {
      case .hour: 18
      case .day: 180
      case .week, .month: 10800
      }
    var startsSegment = true
    for i in series.indices {
      let (date, value) = series[i]
      let endsSegment = i + 1 == series.count || series[i + 1].0.timeIntervalSince(date) > gap
      if startsSegment || endsSegment || value != series[i - 1].1 || value != series[i + 1].1 {
        emit(date, value, startsSegment)
      }
      startsSegment = endsSegment
    }
  }

  static func rates(_ history: History, at date: Date, up: String, down: String)
    -> (up: [Double], down: [Double])
  {
    let upField = SampleValues.Field(up)
    let downField = SampleValues.Field(down)
    var sent = [Double]()
    var received = [Double]()
    sent.reserveCapacity(History.ratePlotCapacity)
    received.reserveCapacity(History.ratePlotCapacity)
    func append(_ p: Point) {
      sent.append(p.values[upField] ?? 0)
      received.append(p.values[downField] ?? 0)
    }
    let remaining = History.ratePlotCapacity - history.live.count
    if remaining > 0 {
      let start = history.live.first?.time ?? date
      let cutoff = date.addingTimeInterval(-900)
      for point in history.recent.reversed() {
        if point.time <= cutoff || sent.count == remaining { break }
        if point.time < start { append(point) }
      }
      sent.reverse()
      received.reverse()
    }
    for point in history.live { append(point) }
    return (sent, received)
  }
}

struct ChartTimeAxis {
  private var tickKey: (Date, Period, Int)?
  private var tickLabels: [String] = []

  private static func time(_ date: Date, period: Period) -> String {
    switch period {
    case .hour, .day:
      date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    case .week, .month: date.formatted(.dateTime.day().month(.abbreviated))
    }
  }

  // All current grids step by whole minutes. Reuse their captions until
  // the minute changes, keeping the precise end date for plotting.
  // A future grid with fractional minutes must use its exact timestamp.
  mutating func times(end: Date, period: Period, ticks: Int) -> [String] {
    let aligned = period.seconds.truncatingRemainder(dividingBy: Double(ticks) * 60) == 0
    let keyDate = aligned
      ? Date(timeIntervalSince1970: floor(end.timeIntervalSince1970 / 60) * 60) : end
    if let key = tickKey, key == (keyDate, period, ticks) { return tickLabels }
    tickKey = (keyDate, period, ticks)
    tickLabels = (0...ticks).map { i in
      Self.time(end.addingTimeInterval(-period.seconds * Double(i) / Double(ticks)), period: period)
    }
    return tickLabels
  }
}
