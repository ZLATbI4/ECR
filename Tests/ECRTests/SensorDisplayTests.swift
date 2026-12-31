import Testing
@testable import ECR

@Test func sensorCatalogPreservesMenuAndHistoryKeys() {
  var s = Snapshot()
  s.thermal = ["FNum": 2, "F0Mn": 1234, "F0Mx": 5678]
  let temperatures = SensorDisplay.temperatures
  let left = SensorDisplay.fan(0, in: s)
  let right = SensorDisplay.fan(1, in: s)
  let catalog = temperatures + [.ssd, .battery, .power, .voltage, .current, left, right]
  #expect(Set(catalog.map(\.id)).count == catalog.count)
  #expect(catalog.allSatisfy { $0.id == "t" + $0.key && SampleValues.thermal.contains($0.key) })
  #expect(temperatures.count == 21)
  #expect(temperatures[3].id == "tcpu")
  #expect(temperatures.allSatisfy { $0.metric.unit == .degrees })
  #expect(temperatures.suffix(2).allSatisfy { $0.low == 15 && $0.high == 45 })
  #expect(temperatures.dropLast(2).allSatisfy { $0.low == 0 && $0.high == 105 })
  #expect(SensorDisplay.battery.metric == .batteryTemperature)
  #expect(SensorDisplay.current.metric.unit == .amps)
  #expect(SensorDisplay.voltage.metric.unit == .volts)
  #expect(SensorDisplay.power.metric.unit == .watts)
  #expect(left.low == 1234 && left.high == 5678)
  #expect(right.metric.title == "Right Fan" && right.metric.unit == .rpm)
  s.thermal = ["FNum": 1]
  #expect(SensorDisplay.fan(0, in: s).metric.title == "Fan")
  s.thermal = Dictionary(uniqueKeysWithValues: catalog.map { ($0.key, 42.0) })
  var history = History()
  history.record(s)
  #expect(catalog.allSatisfy { history.recent.first?.values[$0.id] == 42 })
}
