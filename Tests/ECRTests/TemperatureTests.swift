import Foundation
import Testing

@testable import ECR

@Test func temperaturePreferences() throws {
  let decoder = JSONDecoder()
  let legacy = try decoder.decode(Options.self, from: Data(#"{"sensor":"hot"}"#.utf8))
  #expect(legacy.temperatureUnit == .celsius)
  var options = try decoder.decode(Options.self,
    from: Data(#"{"temperatureUnit":"unknown","sensor":"hot"}"#.utf8))
  #expect(options == legacy)
  options.temperatureUnit = .fahrenheit
  let restored = try decoder.decode(Options.self, from: JSONEncoder().encode(options))
  #expect(restored == options)
  #expect(restored.sensor == "hot")
}

@Test func retiredNotificationPreferences() throws {
  let data = Data(#"{"alerts":true,"limit":75,"memoryLimit":85,"sensor":"hot","interval":5}"#.utf8)
  let options = try JSONDecoder().decode(Options.self, from: data)
  #expect(options.sensor == "hot")
  #expect(options.interval == 5)
  let saved = try JSONEncoder().encode(options)
  let fields = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
  #expect(Set(fields.keys).isDisjoint(with: ["alerts", "limit", "memoryLimit"]))
}

@Test func temperatureLabels() {
  #expect(TemperatureUnit.celsius.format(0) == "0°C")
  #expect(TemperatureUnit.fahrenheit.format(0) == "32°F")
  #expect(TemperatureUnit.fahrenheit.format(100) == "212°F")
  #expect(TemperatureUnit.fahrenheit.format(90) == "194°F")
  #expect(TemperatureUnit.fahrenheit.format(70) == "158°F")
  #expect(TemperatureUnit.celsius.formatDifference(5) == "5°C")
  #expect(TemperatureUnit.fahrenheit.formatDifference(5) == "9°F")
  #expect(Unit.degrees.format(37.5, temperature: .fahrenheit, precise: true) == "99,5°F")
  #expect(Unit.degrees.format(34, temperature: .fahrenheit) == "93°F")
  #expect(Unit.rpm.format(2410, temperature: .fahrenheit) == "2410 rpm")
  #expect(Unit.percent.format(91, temperature: .fahrenheit) == "91%")
}

@MainActor @Test func temperatureSwitchUpdatesMenuAndKeepsRawSamples() throws {
  let model = Monitor(isolated: true)
  var sample = Snapshot()
  sample.thermal = ["cpu": 55, "Tp01": 60, "F0Ac": 2100]
  model.ingest(sample)
  let initial = try #require(StatusStrip(model).items.last)
  #expect(initial.labels == ["55°C"])
  var updates = 0
  model.rebuild = { updates += 1 }
  model.options.temperatureUnit = .fahrenheit
  #expect(updates == 1)
  let changed = try #require(StatusStrip(model).items.last)
  #expect(changed.labels == ["131°F"])
  #expect(changed.rect == initial.rect)
  #expect(model.fans.threshold == 70)
  #expect(model.fans.revision == 0)
  sample.date.addTimeInterval(1)
  sample.thermal["Tp01"] = nil
  model.ingest(sample)
  #expect(model.history.recent.last?.values["tcpu"] == 55)
  model.options.sensor = "Tp01"
  #expect(StatusStrip(model).items.last?.labels == ["140°F"])
  model.options.sensor = "F0Ac"
  #expect(StatusStrip(model).items.last?.labels == ["2100"])
  model.options.sensor = "TH0x"
  #expect(StatusStrip(model).items.last?.labels == ["–"])
  model.options.sensor = "cpu"
  model.options.temperatureUnit = .celsius
  #expect(StatusStrip(model).items.last == initial)
}

@MainActor @Test func temperatureMenuBridgesMissingPollsWithoutFillingHistory() {
  let model = Monitor(isolated: true)
  model.options.interval = 5
  var s = Snapshot()
  s.battery.present = true
  s.thermal = ["cpu": 55, "hot": 61, "Tg0j": 50, "TH0x": 40, "battery": 30, "F0Ac": 2100, "FNum": 1]
  model.ingest(s)
  s.thermal = ["FNum": 1]
  for _ in 0..<2 {
    s.date.addTimeInterval(5)
    model.ingest(s)
    #expect(StatusStrip(model).items.last?.labels == ["55°C"])
    #expect(StatusStrip(model).items.last?.lastKnown == true)
    #expect(model.snapshot.thermal["cpu"] == nil)
    #expect(model.history.live.last?.values["tcpu"] == nil)
  }
  var updates = 0
  model.rebuild = { updates += 1 }
  for (key, label) in [("hot", "61°C"), ("Tg0j", "50°C"), ("TH0x", "40°C"),
                       ("battery", "30°C"), ("F0Ac", "–"), ("TW0P", "–")] {
    model.options.sensor = key
    #expect(StatusStrip(model).items.last?.labels == [label])
  }
  #expect(updates == 6)
  model.options.sensor = "cpu"
  model.options.temperatureUnit = .fahrenheit
  #expect(StatusStrip(model).items.last?.labels == ["131°F"])
  s.date.addTimeInterval(5)
  s.thermal["cpu"] = 60
  model.ingest(s)
  #expect(StatusStrip(model).items.last?.labels == ["140°F"])
  #expect(StatusStrip(model).items.last?.lastKnown == false)
}

@MainActor @Test func temperatureMenuRefreshesAsSoonAsRecentHistoryArrives() async {
  let model = Monitor(isolated: true)
  var history = History()
  history.recent = [Point(time: .now.addingTimeInterval(-60), values: ["tcpu": 52])]
  var displayed = [String]()
  model.rebuild = { displayed = StatusStrip(model).items.last?.labels ?? [] }
  await model.restoreHistory { [history] in history }.value
  #expect(displayed == ["52°C"])
  #expect(model.snapshot.thermal["cpu"] == nil)
}
