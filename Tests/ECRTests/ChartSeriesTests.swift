import Foundation
import Testing

@testable import ECR

@Test func stackedLayersPreserveOrderAndMissingValues() {
  let p = Point(time: .now, values: ["wired": 2, "active": 5, "compressed": 3, "unknown": 19])
  let missing = Point(time: .now, values: ["active": 1])
  let slice = [p, missing][...]
  let memory = ChartSeries.layers(slice, metric: Metric("used", "Memory", .percent), totalBytes: 20)
  #expect(memory.map { $0.count } == [1, 1, 1])
  #expect(memory.compactMap { $0.first?.1 } == [50, 35, 10])
  let other = ChartSeries.layers(slice, metric: Metric("unknown", "Other", .watts), totalBytes: 0)
  #expect(other[0].map { $0.1 } == [19])
  let empty = ChartSeries.layers(slice, metric: .charge, totalBytes: 0)
  #expect(empty.count == 1 && empty[0].isEmpty)
}

@Test func rateSeedUsesOnlyEarlierPointsAndIncludesCustomInterfaces() {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  var s = Snapshot()
  s.date = now
  s.rates = ["vpn7": Pair(incoming: 12, outgoing: 9)]
  var history = History()
  history.record(s)
  history.recent = [-900, -30, -12, 0, 6].map {
    Point(time: now.addingTimeInterval(Double($0)), values: ["downvpn7": -Double($0)])
  }
  let rates = ChartSeries.rates(history, at: now, up: "upvpn7", down: "downvpn7")
  #expect(rates.down == [30, 12, 12])
  #expect(rates.up == [0, 0, 9])
  for i in 1...160 {
    s.date.addTimeInterval(1)
    s.rates["vpn7"]?.incoming = Double(i)
    history.record(s)
  }
  let full = ChartSeries.rates(history, at: s.date, up: "upvpn7", down: "downvpn7")
  #expect(full.down == (11...160).map(Double.init))
}

@Test func timeAxisTracksSamplePeriodAndGridChanges() {
  let date = Date(timeIntervalSince1970: 1_750_000_000)
  var axis = ChartTimeAxis()
  let hour = axis.times(end: date, period: .hour, ticks: 12)
  #expect(hour.count == 13)
  #expect(axis.times(end: date, period: .hour, ticks: 12) == hour)
  let narrow = axis.times(end: date, period: .hour, ticks: 5)
  #expect(narrow.count == 6)
  #expect(narrow.first == hour.first && narrow.last == hour.last)
  let day = axis.times(end: date, period: .day, ticks: 5)
  #expect(day != narrow)
  let next = date.addingTimeInterval(300)
  #expect(axis.times(end: next, period: .day, ticks: 5).first != day.first)
  #expect(axis.times(end: date, period: .hour, ticks: 12) == hour)
}

@Test func chartVerticesKeepPlateauEdgesGapsAndSinglePoints() {
  let start = Date(timeIntervalSince1970: 0)
  let times = [0, 6, 12, 18, 24, 30, 48, 67, 90]
  let values = [4.0, 4, 4, 5, 4, 4, 4, 4, 4]
  let series = zip(times, values).map { (start.addingTimeInterval(Double($0)), $1) }
  var vertices = [Int]()
  var starts = [Int]()
  ChartSeries.vertices(series, period: .hour) { date, value, first in
    let t = Int(date.timeIntervalSince(start))
    vertices.append(t)
    if first { starts.append(t) }
    #expect(value == (t == 18 ? 5 : 4))
  }
  #expect(vertices == [0, 12, 18, 24, 48, 67, 90])
  #expect(starts == [0, 67, 90])
  ChartSeries.vertices([], period: .day) { _, _, _ in Issue.record("Unexpected empty plot vertex") }
}

@Test func axisMinuteBoundaryAndFractionalGrid() {
  let start = Date(timeIntervalSince1970: 1_800_000_000)
  for ticks in [5, 8, 12] {
    var axis = ChartTimeAxis()
    for offset in [0, 29, 30, 59, 60, 61, -1] {
      let date = start.addingTimeInterval(Double(offset))
      var uncached = ChartTimeAxis()
      let expected = uncached.times(end: date, period: .hour, ticks: ticks)
      #expect(axis.times(end: date, period: .hour, ticks: ticks) == expected)
    }
  }
}
