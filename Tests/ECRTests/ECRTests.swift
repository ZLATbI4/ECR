import AppKit
import Foundation
import MacStats
import Testing

@testable import ECR

@Test func inactiveIsFree() {
  let m = Memory(
    raw: [
      "active": 9.62, "inactive": 9.5, "free": 1, "wired": 4.04, "compressed": 6.99,
      "anonymous": 12.09, "purgeable": 0.04,
    ], total: 32)
  #expect(abs(m.used - 20.65) < 0.001)
  #expect(m.free == 10.5)
  #expect(abs(m.apps - 12.05) < 0.001)
  #expect(m.pressurePercent.rounded() == 34)
}

@Test func networkIs64BitAndNoTunnelDuplication() {
  let p = Pair(incoming: 207_433_113_304, outgoing: 63_415_437_829)
  let q = Pair(incoming: 207_433_116_330, outgoing: 63_415_437_937)
  #expect(q.since(p).rate(2) == Pair(incoming: 1513, outgoing: 54))
  #expect(p.since(q) == Pair())
  #expect(q.since(nil) == Pair())
  #expect(Snapshot.sum(["utun0": p, "en0": p], "") == p)
  #expect(Snapshot.sum(["utun0": p, "en0": q], "utun0") == p)
}

@Test func nettopRows() {
  let rows = NetworkTasks.parse(",bytes_in,bytes_out,\nMy.App.1,13123,5566,\nInvalid,,23\n")
  #expect(rows.count == 1)
  #expect(rows["My.App.1"]?.outgoing == 5566)
}

@Test func temperatures() {
  let t = Thermal.readings(["Tp01": 57, "Tp05": 53, "Tp1h": 4.633, "Tp0D": 6.7, "Tg0j": 60])
  #expect(t["cpu"] == 55)
  #expect(t["hot"] == 57)
  #expect(t["eff"] == nil)
  #expect(t["gpu"] == 60)
  #expect(Thermal.readings([:])["cpu"] == nil)
}

@Test func batteryReadings() {
  let readings: Values = ["CurrentCapacity": 1800, "MaxCapacity": 4500, "CycleCount": 1234]
  let b = Battery(readings: readings, maximum: 91)
  #expect(b.charge == 40)
  #expect(b.maximum == 91)
  #expect(b.cycles == 1234)
  #expect(Metric.cycleCount.unit.format(1234, precise: true) == "1234")
  #expect(Metric.maximumCapacity.unit.format(91) == "91%")
  let empty = Battery(
    readings: ["CurrentCapacity": 0, "MaxCapacity": 100, "CycleCount": 0], maximum: nil)
  #expect(empty.charge == 0 && empty.cycles == 0 && empty.maximum == nil)
  let absent = Battery(readings: [:], maximum: 99)
  #expect(absent.charge == nil && absent.cycles == nil && absent.maximum == nil)
  let invalid = Battery(
    readings: ["CurrentCapacity": 1, "MaxCapacity": 0, "CycleCount": -1], maximum: 101)
  #expect(invalid.charge == nil && invalid.maximum == nil && invalid.cycles == nil)
  #expect(Battery(charge: .nan, cycles: 1.5).cycles == nil)
  #expect(
    Battery(readings: ["CurrentCapacity": 101, "MaxCapacity": 100], maximum: nil).charge == nil)
}

@Test func batteryHealthReport() {
  func capacity(_ token: String) -> Double? {
    let json =
      #"{"SPPowerDataType":[{},{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":\#(token)}}]}"#
    return Battery.maximumCapacity(in: Data(json.utf8))
  }
  #expect(capacity("\"86%\"") == 86)
  #expect(capacity("\" 91 %\"") == 91)
  #expect(capacity("100") == 100)
  #expect(capacity("null") == nil)
  #expect(capacity("true") == nil)
  #expect(capacity("\"105%\"") == nil)
  #expect(capacity("\"Unavailable\"") == nil)
  #expect(Battery.maximumCapacity(in: Data()) == nil)
}

@Test func batteryHistoryAndThermalSensors() throws {
  var h = History()
  var s = Snapshot()
  s.date = Date(timeIntervalSince1970: 1_800_000_000)
  s.thermal = Thermal.readings(["Tp01": 56, "Tg0j": 62, "TH0x": 44, "TB1T": 33])
  s.battery = Battery(charge: 70, maximum: 95, cycles: 299)
  h.record(s)
  s.date.addTimeInterval(1)
  s.battery = Battery(charge: 72, maximum: 94, cycles: 300)
  h.record(s)
  let restored = try PropertyListDecoder().decode(
    History.self, from: PropertyListEncoder().encode(h))
  for series in [restored.recent, restored.minutes, restored.hours] {
    let values = try #require(series.last?.values)
    #expect(values["battery"] == 71 && values["tbattery"] == 33)
    #expect(values[Metric.maximumCapacity.id] == 94)
    #expect(values[Metric.cycleCount.id] == 300)
    #expect(values["tcpu"] == 56 && values["tTg0j"] == 62 && values["tTH0x"] == 44)
    #expect(values["cpu"] == nil && values["gpu"] == nil && values["disk"] == nil)
    #expect(values["core0"] == nil && values["read"] == nil && values["write"] == nil)
  }
  h.record(Snapshot())
  #expect(h.live.last?.values[Metric.charge.id] == nil)
}

@Test func historyRoundTrip() throws {
  var h = History()
  var s = Snapshot()
  s.date = Date(timeIntervalSince1970: 1_800_000_000)
  s.steps = ["en0": Pair(incoming: 200, outgoing: 5)]
  s.thermal = ["Tp01": 40]
  h.record(s)
  s.date.addTimeInterval(1)
  s.thermal["Tp01"] = 60
  h.record(s)
  #expect(h.recent.count == 1)
  #expect(h.recent.first?.values["tTp01"] == 50)
  #expect(h.totals(days: 1, id: "", now: s.date).incoming == 400)
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  try h.save(to: file, at: s.date)
  let restored = History.load(from: file, at: s.date)
  #expect(restored.session.isEmpty)
  #expect(restored.hours.count == 1)
  #expect(restored.totals(days: 1, id: "", now: s.date).outgoing == 10)
  #expect(restored.series(.hour, now: s.date.addingTimeInterval(3601)).isEmpty)
}

@Test func samplingGapsAndResets() {
  var points = [Point]()
  for n in [0, 1, 5, 6, 7, 12] {
    History.append(
      Point(time: Date(timeIntervalSince1970: Double(n)), values: ["cpu": Double(n)]), to: &points,
      bucket: 6, limit: 2)
  }
  #expect(points.count == 2)
  #expect(points.first?.values["cpu"] == 6.5)
  History.append(
    Point(time: Date(timeIntervalSince1970: 4), values: ["cpu": 12]), to: &points, bucket: 6,
    limit: 2)
  #expect(points.count == 1)
}

@MainActor @Test func menuBar() {
  let model = Monitor(isolated: true)
  let strip = StatusStrip(model)
  #expect(model.options == Options())
  #expect(strip.items.map(\.module) == [.network, .memory, .sensors])
  for item in strip.items {
    #expect(strip.image(for: item).size == item.rect.size)
  }
  #expect(Format.gb(20.76 * 1_073_741_824) == "20,76 GB")
  #expect(Format.bytes(80 * 1024, speed: true, compact: true) == "80 KB/s")
}

@MainActor @Test func delayedHover() async throws {
  let model = Monitor(isolated: true)
  let m = Metric("tcpu", "CPU", .degrees)
  model.setHover(m)
  try await Task.sleep(for: .milliseconds(170))
  #expect(model.hover == m)
  model.setHover(nil)
  model.hold()
  try await Task.sleep(for: .milliseconds(300))
  #expect(model.hover == m)
  model.setHover(.fans, instant: true)
  #expect(model.hover == .fans)
  model.setHover(nil, instant: true)
  #expect(model.hover == nil)
}

@MainActor @Test func statusModesKeepIndependentButtons() {
  let model = Monitor(isolated: true)
  model.options.enabled = [.network, .sensors]
  #expect(StatusStrip(model).items.map(\.module) == [.network, .sensors])
  model.options.combined = true
  #expect(StatusStrip(model).items.count == 1)
  model.options.combined = false
  model.options.enabled.insert(.memory)
  #expect(StatusStrip(model).items.map(\.module) == [.network, .memory, .sensors])
}

@MainActor @Test func lateHoverExitDoesNotClearNewRow() async throws {
  let model = Monitor(isolated: true)
  let old = Metric("tcpu", "CPU", .degrees)
  model.hoverRow(old, true)
  model.hoverRow(.fans, true)
  model.hoverRow(old, false)
  try await Task.sleep(for: .milliseconds(175))
  #expect(model.hover == .fans)
  model.hold()
}

@Test func memoryLeadersAreBoundedAndSorted() async throws {
  let snapshot = await MemoryRanking().memoryLeaders()
  try #require(!snapshot.isEmpty)
  #expect(snapshot.count <= 5)
  #expect(Set(snapshot.map(\.id)).count == snapshot.count)
  #expect(snapshot.allSatisfy { $0.memory > 0 && !$0.name.isEmpty })
  #expect(snapshot.map(\.memory) == snapshot.map(\.memory).sorted(by: >))
}

@Test func threeModulesAndLegacySettings() throws {
  #expect(Module.allCases == [.network, .memory, .sensors])
  let old = Data(
    #"{"enabled":["Time","Memory","Weather","Disks","CPU & GPU","Battery"],"city":"Example","sensor":"hot","hidden":["tPSTR"],"interface":"en4","interval":2,"combined":true,"ip":true}"#
      .utf8)
  let options = try JSONDecoder().decode(Options.self, from: old)
  #expect(options.enabled == [.memory])
  #expect(options.combined)
  #expect(!options.publicIPEnabled) // Legacy ipify consent is provider-specific.
  #expect(options.hidden == ["tPSTR"])
  #expect(options.sensor == "hot" && options.interface == "en4" && options.interval == 2)
  let saved = try JSONEncoder().encode(options)
  #expect(!String(decoding: saved, as: UTF8.self).contains("city"))
  #expect(try JSONDecoder().decode(Options.self, from: saved) == options)
  let removed = Data(#"{"enabled":["CPU & GPU","Disks","Battery"],"interval":5}"#.utf8)
  let fallback = try JSONDecoder().decode(Options.self, from: removed)
  #expect(fallback.enabled == [.network, .memory, .sensors])
  #expect(fallback.interval == 5)
}

@Test func compatibleSamplesAndBoundaries() throws {
  struct OldPoint: Codable, Equatable {
    let time: Date
    let values: [String: Double]
    let n: Int
  }
  let end = Date(timeIntervalSince1970: 1_800_000_000)
  let values = [
    "tTp01": 55.6, "downen8": 123.0, "up": 0.0, "volume/Other": 72.0,
    "wired": 20_100_230_400.0, "core26": 0.5, "core0": 14.0, "disk": 62.0, "cpu": 54.0,
    "read": 10.0, "tcustom": 4.0,
  ]
  let original = OldPoint(time: end, values: values, n: 3)
  let encoder = PropertyListEncoder()
  let decoder = PropertyListDecoder()
  var point = try decoder.decode(Point.self, from: encoder.encode(original))
  #expect(point.values["tmissing"] == nil && point.values["compressed"] == nil)
  #expect(try decoder.decode(OldPoint.self, from: encoder.encode(point)) == original)
  point.add(Point(time: end, values: ["up": 4, "downen8": 127, "active": 5]))
  #expect(point.values["up"] == 1)
  #expect(point.values["downen8"] == 124)
  #expect(point.values["active"] == 5)
  #expect(point.values["volume/Other"] == 72)
  var h = History()
  h.hours = [-604801, -604800, -1800, 0, 1].map {
    Point(time: end.addingTimeInterval(Double($0)), values: ["cpu": 1])
  }
  #expect(h.series(.week, now: end).count == 3)
  #expect(h.series(.month, now: end).count == 4)
  #expect(h.series(.week, now: end.addingTimeInterval(-700000)).isEmpty)
}

@Test func boundedProcessRanking() async {
  var counters = [String: Pair]()
  for i in [1, 4, 7, 2, 9, 8, 3, 6, 5] {
    let id = "Task.\(i)"
    let pair = Pair(incoming: Double(10 - i), outgoing: 1)
    counters[id] = pair
  }
  let network = await NetworkTasks().leaders(
    in: counters, since: counters.mapValues { _ in Pair() }, elapsed: 2)
  #expect(network.map(\.id) == (1...5).map { "Task.\($0)" })
  #expect(network.first?.io.incoming == 4.5)
}

@MainActor @Test func coalescesRepeatedHoverAndCancelsPendingEntry() async throws {
  let model = Monitor(isolated: true)
  let cpu = Metric("tcpu", "CPU", .degrees)
  var shown = [String]()
  model.showSide = { shown.append($0?.id ?? "none") }
  model.setHover(cpu, instant: true)
  model.setHover(cpu, instant: true)
  model.setHover(.fans)
  model.setHover(nil, instant: true)
  try await Task.sleep(for: .milliseconds(120))
  #expect(shown == ["tcpu", "none"])
  #expect(model.hover == nil)
}

@Test func publicIPResponse() {
  let info = PublicIP.parse(Data(#"{"ip":"192.0.2.1","country":"DE"}"#.utf8))
  #expect(info?.ip == "192.0.2.1")
  #expect(info?.flag == "🇩🇪")
  let unknown = PublicIP.parse(Data(#"{"ip":"2001:db8::1","country":null}"#.utf8))
  #expect(unknown?.ip == "2001:db8::1")
  #expect(unknown?.flag == nil)
  #expect(PublicIP(ip: "192.0.2.1", country: "??").flag == nil)
  #expect(PublicIP.parse(Data(#"{"ip":"invalid","country":"DE"}"#.utf8)) == nil)
}

#if DEBUG
  @MainActor @Test func publicIPRefresh() async {
    let model = Monitor(isolated: true)
    model.current = .network
    model.isolatedIPLookup = { PublicIP(ip: "192.0.2.1", country: "DE") }
    #expect(model.refreshPublicIP(force: true) == nil)
    model.options.publicIPEnabled = true
    let first = model.refreshPublicIP()
    #expect(model.refreshPublicIP(force: true) == nil)
    await first?.value
    #expect(model.publicIP?.flag == "🇩🇪")
    #expect(model.refreshPublicIP() == nil)
    model.isolatedIPLookup = { PublicIP(ip: "192.0.2.2", country: "FR") }
    await model.refreshPublicIP(force: true)?.value
    #expect(model.publicIP?.ip == "192.0.2.2")
    #expect(model.publicIP?.flag == "🇫🇷")
    let pending = model.refreshPublicIP(force: true)
    model.options.publicIPEnabled = false
    await pending?.value
    #expect(model.publicIP == nil)
  }
#endif

@Test func glassPreferencesMigrateAndPersist() throws {
  let decoder = JSONDecoder()
  var options = try decoder.decode(Options.self, from: Data(#"{"interval":5}"#.utf8))
  #expect(options.interval == 5)
  #expect(options.panelTint == .ocean)
  #expect(options.transparency == 0.65)
  for tint in PanelTint.allCases {
    options.panelTint = tint
    options.transparency = 0.25
    let data = try JSONEncoder().encode(options)
    #expect(try decoder.decode(Options.self, from: data) == options)
  }
}

@Test func invalidAppearancePreservesOtherPreferences() throws {
  let data = Data(#"{"panelTint":"future","transparency":2,"sensor":"hot"}"#.utf8)
  let options = try JSONDecoder().decode(Options.self, from: data)
  #expect(options.panelTint == .ocean)
  #expect(options.transparency == 1)
  #expect(options.sensor == "hot")
}

@MainActor @Test func addressCopiesWithoutCountryOrFormatting() {
  let board = NSPasteboard.withUniqueName()
  defer { board.releaseGlobally() }
  for address in ["192.0.2.1", "2001:0db8:1234:5678:abcd:ef01:2345:6789"] {
    #expect(AddressButton.copy(address, to: board))
    #expect(board.string(forType: .string) == address)
  }
}

@MainActor @Test func addressCopyFeedback() {
  let success = AddressButton.Feedback(source: .local, success: true)
  #expect(success.message == "Copied to clipboard")
  let failed = AddressButton.Feedback(source: .publicIP, success: false)
  #expect(failed.message == "Couldn’t copy IP address")
}

@MainActor @Test func cacheResultExpires() async {
  let cache = CacheAction()
  let first = cache.showResult("Cancelled")
  let start = ContinuousClock.now
  let latest = cache.showResult("Cache   2 GB → 1 GB")
  await first.value
  #expect(first.isCancelled)
  #expect(cache.message == "Cache   2 GB → 1 GB")
  await latest.value
  #expect(start.duration(to: .now) >= .milliseconds(3500))
  #expect(cache.message.isEmpty)
}

@Test func ratePlotKeepsOnlyVisibleSamples() {
  #expect(Period.allCases == [.hour, .day, .week, .month])
  var history = History()
  var sample = Snapshot()
  for i in 0..<302 {
    sample.date = Date(timeIntervalSince1970: Double(i))
    history.record(sample)
  }
  #expect(history.live.count == 150)
  #expect(history.live.first?.time == Date(timeIntervalSince1970: 152))
  #expect(history.live.last?.time == sample.date)
  #expect(history.series(.hour, now: sample.date).first?.time == Date(timeIntervalSince1970: 0))
}

@Test @MainActor func fanResetDuringRefresh() {
  let model = Monitor(isolated: true)
  let fans = model.fans
  var sample = Snapshot()
  sample.thermal = ["F0Md": 0, "F1Md": 0]
  #expect(fans.profile == .system)
  fans.select(.high)
  #expect(fans.targets.left == 6800 && fans.targets.right == 6800)
  #expect(fans.label(sample) == "System Controlled")
  #expect(fans.checkedProfile(sample) == .high)
  fans.select(.system)
  #expect(fans.profile == .system)
  fans.select(.high)
  #expect(fans.running == .high)
  sample.thermal = ["F0Md": 1, "F1Md": 1]
  model.ingest(sample)
  #expect(fans.label(sample) == "High")
  fans.select(.system)
  model.ingest(sample)
  #expect(fans.message == "System control restored.")
  #expect(fans.label(sample) == "Manual")
  #expect(fans.checkedProfile(sample) == nil)
  fans.select(.medium)
  #expect(fans.running == .medium)
  fans.adjust(leftFan: true, rpm: 5100, snapshot: sample)
  #expect(fans.running == .medium)
  fans.commitAdjustment()
  #expect(fans.running == .custom)
  fans.select(.rules)
  #expect(fans.running == .rules)
}

@Test @MainActor func fanMenuRequiresBothAutomaticReadings() async throws {
  let model = Monitor(isolated: true)
  model.setHover(.fans, instant: true)
  var dismissed = false
  model.dismiss = { dismissed = true }
  model.snapshot.thermal = ["F0Md": 0, "F1Md": 1]
  model.fans.select(.high)
  model.resetFans()
  for _ in 0..<100 where !model.fans.message.contains("not confirmed") {
    try await Task.sleep(for: .milliseconds(10))
  }
  #expect(!dismissed)
  #expect(model.fans.message.contains("not confirmed"))
  model.snapshot.thermal["F1Md"] = 0
  model.resetFans()
  for _ in 0..<100 where !model.fans.message.isEmpty {
    try await Task.sleep(for: .milliseconds(10))
  }
  #expect(!dismissed)
  #expect(model.hover == .fans)
  #expect(model.fans.label(model.snapshot) == Fans.Profile.system.rawValue)
  #expect(model.fans.message.isEmpty)
}

#if DEBUG

private final class FanStub: NSObject, NSXPCListenerDelegate, ECRFanService {
  enum Mode { case normal, delayed, reject, disconnect }
  let mode: Mode
  init(_ mode: Mode = .normal) { self.mode = mode }

  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    if mode == .disconnect {
      connection.invalidate()
      return false
    }
    connection.exportedInterface = NSXPCInterface(with: ECRFanService.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }

  func apply(_ left: Int32, right: Int32, threshold: Int32, seconds: Int32,
             reply: @escaping (Int32) -> Void) {
    if mode == .delayed { Thread.sleep(forTimeInterval: 0.08) }
    if mode == .reject { reply(6); return }
    reply(left == right && (left == 6800 || left == 4558) && seconds == -1 ? 100 : 6)
  }

  func heartbeat(_ reply: @escaping (Int32) -> Void) { reply(100) }
  func reset(_ reply: @escaping (Int32) -> Void) { reply(0) }
}

@Test @MainActor func anonymousFanTransportOutcomes() async throws {
  for mode in [FanStub.Mode.delayed, .reject, .disconnect] {
    let stub = FanStub(mode)
    let listener = NSXPCListener.anonymous()
    listener.delegate = stub
    listener.resume()
    defer { listener.invalidate(); withExtendedLifetime(stub) {} }
    let fans = Fans(isolated: true)
    fans.connectFixture(listener.endpoint)
    fans.select(.high)
    var completions = 0
    if mode == .delayed {
      fans.stop { completions += 1 }
      fans.stop { completions += 1 }
    }
    for _ in 0..<200 where fans.busy { try await Task.sleep(for: .milliseconds(10)) }
    #expect(!fans.busy && fans.running == .system && fans.profile == .system)
    #expect(completions == (mode == .delayed ? 1 : 0))
    #expect(fans.needsRecovery == (mode == .disconnect))
    if mode == .reject { #expect(fans.message.contains("conflict")) }
    if mode == .disconnect {
      #expect(fans.message.contains("disconnected"))
      var stale = Snapshot()
      stale.thermal = ["F0Md": 0, "F1Md": 0]
      #expect(fans.checkedProfile(stale) == nil)
      fans.configure(stale)
      #expect(fans.checkedProfile(stale) == .system)
    }
  }
}

@Test @MainActor func fanClientReplies() async throws {
  let stub = FanStub()
  let listener = NSXPCListener.anonymous()
  listener.delegate = stub
  listener.resume()
  defer { listener.invalidate(); withExtendedLifetime(stub) {} }
  let model = Monitor(isolated: true)
  let fans = model.fans
  var dismissed = false
  model.dismiss = { dismissed = true }
  model.setHover(.fans, instant: true)
  model.snapshot.thermal = ["F0Md": 0, "F1Md": 0]
  fans.connectFixture(listener.endpoint)
  for _ in 0..<12 {
    fans.select(.high)
    fans.select(.medium)
  }
  for _ in 0..<100 where fans.running != .medium {
    try await Task.sleep(for: .milliseconds(10))
  }
  #expect(fans.running == .medium)
  fans.select(.high)
  fans.select(.medium)
  model.resetFans()
  model.resetFans()
  fans.select(.high)
  #expect(fans.profile == .system)
  for _ in 0..<100 where fans.busy || !fans.message.isEmpty {
    try await Task.sleep(for: .milliseconds(10))
  }
  #expect(!dismissed)
  #expect(model.hover == .fans)
  #expect(!fans.busy)
  #expect(fans.message.isEmpty)
}
#endif

@Test @MainActor func fanSlidersFollowProfileAndResetCancelsEdits() async throws {
  let fans = Fans()
  var s = Snapshot()
  s.thermal = ["F0Tg": 2317, "F1Tg": 2502, "F0Md": 0, "F1Md": 0]
  #expect(fans.displayedTargets(s).right == 2502)
  fans.select(.high)
  #expect(fans.displayedTargets(s).left == 6800)
  fans.adjust(leftFan: true, rpm: 5200, snapshot: s)
  #expect(fans.label(s) == "Custom")
  #expect(fans.targets.right == 6800)
  fans.commitAdjustment()
  #expect(fans.running == .custom)
  fans.select(.medium)
  #expect(fans.displayedTargets(s).right == 4558)
  fans.adjust(leftFan: false, rpm: 4200, snapshot: s)
  fans.stop()
  try await Task.sleep(for: .milliseconds(400))
  #expect(fans.profile == .system)
  #expect(!fans.busy)
}

@Test @MainActor func fanQuitVerifiesBothModes() async {
  let model = Monitor(isolated: true)
  model.snapshot.thermal = ["F0Md": 1, "F1Md": 0]
  model.fans.select(.high)
  let first = await model.restoreFansBeforeQuit()
  #expect(!first)
  model.snapshot.thermal["F0Md"] = 0
  let second = await model.restoreFansBeforeQuit()
  #expect(second)
  #expect(!model.fans.busy)
}

@Test @MainActor func fanPanelSurvivesDiagonalTravel() async throws {
  let model = Monitor(isolated: true)
  let sensor = Metric("tTW0P", "AirPort", .degrees)
  var distance: CGFloat = 120
  model.distanceToFanPanel = { distance }
  model.setHover(.fans, instant: true)
  model.hoverRow(sensor, true)
  distance = 60
  try await Task.sleep(for: .milliseconds(140))
  #expect(model.hover == .fans)
  distance = 0
  model.hoverRow(sensor, false)
  try await Task.sleep(for: .milliseconds(240))
  #expect(model.hover == .fans)
  distance = 80
  model.hoverRow(sensor, true)
  try await Task.sleep(for: .milliseconds(160))
  #expect(model.hover == sensor)
  model.setHover(.fans, instant: true)
  model.hoverRow(sensor, true)
  model.setHover(nil, instant: true)
  try await Task.sleep(for: .milliseconds(160))
  #expect(model.hover == nil)
}

@Test @MainActor func optionalHardware() async {
  let model = Monitor(isolated: true)
  model.options.sensor = "battery"
  model.latest = ["battery": 30, "F1Ac": 3400]
  var s = Snapshot()
  s.thermal = ["FNum": 0, "cpu": 45, "F0Ac": 0]
  model.ingest(s)
  #expect(!model.showsFanControl)
  #expect(model.snapshot.fanCount == 0)
  #expect(model.selectedSensor == "cpu")
  #expect(model.options.sensor == "battery")
  s.battery = Battery(readings: ["CycleCount": 0], maximum: nil)
  model.ingest(s)
  #expect(model.selectedSensor == "battery")
  #expect(!model.showsFanControl)
  model.options.sensor = "F1Ac"
  s.battery = Battery()
  s.thermal = ["FNum": 1, "F0Ac": 0]
  model.ingest(s)
  #expect(model.selectedSensor == "F0Ac")
  #expect(!model.showsFanControl)
  #expect(s.fanName(0) == "Fan")
  var parked = s
  parked.thermal.merge(["F0Md": 0, "F0Mn": 1200, "F0Mx": 5200, "F0Tg": 0]) { _, new in new }
  #expect(parked.singleFanRange == 1200...5200)
  parked.thermal["F0Ac"] = 1800
  #expect(parked.singleFanRange == 1200...5200)
  parked.thermal["F0Ac"] = 6100
  #expect(parked.singleFanRange == nil)
  s.thermal.merge(["F0Md": 0, "F0Mn": 1200, "F0Mx": 5200, "F0Tg": 1400]) { _, new in new }
  model.ingest(s)
  let fans = model.fans
  #expect(model.showsFanControl)
  #expect(fans.label(s) == "System Controlled")
  fans.select(.medium)
  #expect(fans.targets.left == 3200)
  fans.select(.high)
  #expect(fans.targets.left == 5200)
  s.thermal["F0Md"] = 1
  #expect(fans.label(s) == "High")
  fans.adjust(leftFan: true, rpm: 1100, snapshot: s)
  #expect(fans.targets.left == 1200)
  fans.commitAdjustment()
  #expect(!fans.automatic([:]))
  #expect(await model.restoreFansBeforeQuit())
}

@MainActor @Test func rowFeedbackIsImmediateAndOldSideCannotDismissNewRow() async throws {
  let m = Monitor(isolated: true)
  let a = SensorsView.list[0], b = SensorsView.list[1]
  let first = m.rows.light(a, .line), second = m.rows.light(b, .line)
  m.setHover(a, instant: true)
  m.hoverRow(b, true)
  #expect(second.lit && !first.lit && m.hover == a)
  m.sideHover(a, inside: false)
  for _ in 0..<60 where m.hover != b { try await Task.sleep(for: .milliseconds(5)) }
  #expect(m.hover == b)
  m.hoverRow(b, true, source: .breakdown)
  m.hoverRow(b, false)
  #expect(!second.lit && m.rows.light(b, .breakdown).lit)
  m.setHover(nil, instant: true)
  #expect(!m.rows.light(b, .breakdown).lit)
}

@Test func partialReadingsKeepTheirOwnDivisor() throws {
  var point = Point(time: .now, values: ["tTp01": 40, "other": 0])
  point.add(Point(time: .now, values: ["late": 3]))
  let data = try PropertyListEncoder().encode(point)
  point = try PropertyListDecoder().decode(Point.self, from: data)
  point.add(Point(time: .now, values: ["tTp01": 60, "other": 10, "late": 5]))
  #expect(point.values["tTp01"] == 50)
  #expect(point.values["other"] == 5)
  #expect(point.values["late"] == 4)
}

@Test func invalidCountersAndCadence() throws {
  #expect(NetworkTasks.parse("App.1,inf,2\nApp.2,NaN,3\nApp.3,-1,2").isEmpty)
  for n in [-1, 0, 3, 100000] {
    let options = try JSONDecoder().decode(Options.self, from: Data("{\"interval\":\(n)}".utf8))
    #expect(options.interval == 1)
  }
}

@Test func boundedChildCollection() async {
  let collector = Collector()
  let slow = Task { await collector.read("/bin/sleep", ["5"], timeout: .seconds(6)) }
  try? await Task.sleep(for: .milliseconds(60))
  let start = ContinuousClock.now
  slow.cancel()
  #expect(await slow.value == nil)
  #expect(await collector.read("/bin/sleep", ["5"], timeout: .milliseconds(80)) == nil)
  #expect(ContinuousClock.now - start < .seconds(2))
  #expect(await collector.read("/usr/bin/printf", ["overflow"], timeout: .seconds(1), limit: 3) == nil)
  #expect(await collector.read("/usr/bin/false", [], timeout: .seconds(1)) == nil)
  #expect(await collector.read("/usr/bin/printf", ["done"], timeout: .seconds(1)) == Data("done".utf8))
}

@Test @MainActor func invalidFanRangeCancelsDraftAndPreservesReset() {
  let fans = Fans(isolated: true)
  var sample = Snapshot()
  sample.thermal = ["FNum": 1, "F0Ac": 1800, "F0Md": 0, "F0Mn": 1200, "F0Mx": 5200, "F0Tg": 1400]
  fans.configure(sample)
  fans.adjust(leftFan: true, rpm: 2000, snapshot: sample)
  #expect(fans.editing)
  sample.thermal["F0Mx"] = 900
  fans.configure(sample)
  fans.select(.high)
  #expect(!fans.available && !fans.editing && fans.profile == .system)
  sample.thermal["F0Mx"] = 5200
  fans.configure(sample)
  fans.select(.medium)
  sample.thermal["F0Mx"] = 900
  fans.configure(sample)
  #expect(fans.busy && fans.needsRecovery && fans.invalidHardware)
  fans.select(.system)
  #expect(!fans.busy && fans.profile == .system)
}

@Test @MainActor func peakOutlivesTraceAndResetClearsIt() {
  let model = Monitor(isolated: true)
  var s = Snapshot()
  for i in 0...151 {
    s.rates = ["en0": Pair(incoming: i == 0 ? 500 : 1, outgoing: 2)]
    model.ingest(s)
  }
  #expect(model.history.peaks["en0"]?.incoming == 500)
  #expect(model.history.live.first?.values["downen0"] == 1)
  model.resetSession()
  #expect(model.history.peaks.isEmpty && model.history.live.count == 150)
}

@Test @MainActor func finalHistoryFollowsSlowSaveAndCorruptionIsPreserved() async throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let file = folder.appending(path: "history.plist")
  #expect(History.load(from: file).recent.isEmpty)
  var h = History()
  h.record(Snapshot())
  let writer = HistoryWriter { copy in
    if copy.recent.count == 1 { Thread.sleep(forTimeInterval: 0.1) }
    try copy.save(to: file)
  }
  writer.submit(h) { Issue.record("Save failed") }
  #expect(!writer.idle)
  var later = Snapshot()
  later.date.addTimeInterval(60)
  h.record(later)
  #expect(await writer.flush(h))
  #expect(History.load(from: file).recent.count == 2)
  h.recent.reverse()
  try h.save(to: file)
  let original = try Data(contentsOf: file)
  let recovered = try History.restore(from: file) { Issue.record("Unexpected migration"); return History() }
  #expect(recovered.recent.isEmpty)
  let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
  let backup = try #require(files.first { $0.pathExtension == "backup" })
  #expect(try Data(contentsOf: backup) == original)
  let failing = HistoryWriter { _ in throw CocoaError(.fileWriteUnknown) }
  #expect(await failing.flush(h) == false)
}

@Test @MainActor func sliderWritesOnlyFinalValue() throws {
  var writes = [Data]()
  let m = Monitor(isolated: true, optionSink: { writes.append($0) })
  for i in 0...20 { m.options.transparency = Double(i) / 20 }
  #expect(writes.isEmpty)
  m.flushOptions()
  m.options.transparency = 1
  m.flushOptions()
  #expect(writes.count == 1)
  #expect(try JSONDecoder().decode(Options.self, from: #require(writes.last)).transparency == 1)
  m.options.transparency = 0.5
  m.options.combined = true
  m.flushOptions()
  #expect(writes.count == 2)
  #expect(try JSONDecoder().decode(Options.self, from: #require(writes.last)) == m.options)
}

@Test @MainActor func sourceChangesAndCloseCancelStaleInput() async throws {
  let m = Monitor(isolated: true)
  let a = Metric("used", "Memory Used", .percent)
  let b = Metric("pressure", "Pressure", .percent)
  m.hoverRow(a, true, instant: true)
  m.hoverRow(b, true, source: .bar)
  m.hoverRow(a, false)
  m.sideHover(a, inside: true)
  for _ in 0..<60 where m.hover != b { try await Task.sleep(for: .milliseconds(5)) }
  #expect(m.hover == b)
  m.hoverRow(a, true)
  m.hoverRow(b, false, source: .bar)
  m.setHover(nil, instant: true)
  try await Task.sleep(for: .milliseconds(90))
  #expect(m.hover == nil && !m.rows.light(a, .line).lit)
}

@Test @MainActor func chartPointerTracksNearestWithoutRedundantUpdates() {
  let pointer = ChartPointer()
  let t = Date(timeIntervalSince1970: 0)
  let points = [(t, 1.0), (t.addingTimeInterval(10), 2.0)]
  let x = { (d: Date) in CGFloat(d.timeIntervalSince1970) }
  #expect(!pointer.move(to: -2, in: [], x: x))
  #expect(pointer.selected(in: points, x: x)?.1 == 1)
  #expect(!pointer.move(to: 5, in: points, x: x))
  #expect(pointer.selected(in: points, x: x)?.1 == 1)
  #expect(pointer.selected(in: points, x: { x($0) / 2 })?.1 == 2)
  #expect(pointer.move(to: 6, in: points, x: x))
  #expect(!pointer.move(to: 20, in: points, x: x))
  #expect(pointer.selected(in: [(t, 9.0)], x: x)?.1 == 9)
  #expect(pointer.move(to: nil, in: points, x: x))
  #expect(pointer.selected(in: points, x: x) == nil)
}

@Test @MainActor func hiddenSensorReadoutsCatchUpWithStaleAndZeroValues() {
  let model = Monitor(isolated: true)
  var sample = Snapshot()
  model.current = .sensors
  sample.thermal = ["Tp01": 35]
  model.ingest(sample)
  let cell = model.readings.readout("Tp01", latest: model.latest)
  #expect(!cell.stale && cell.value == 35)
  model.current = .memory
  sample.thermal = ["Tp01": 43]
  model.ingest(sample)
  sample.thermal = [:]
  model.ingest(sample)
  #expect(cell.value == 35 && !cell.stale)
  model.current = .sensors
  model.refreshPanel(.sensors)
  #expect(cell.value == 43 && cell.stale)
  sample.thermal = ["Tp01": 0]
  model.ingest(sample)
  #expect(cell.value == 0 && !cell.stale)
  #expect(cell === model.readings.readout("Tp01", latest: model.latest))
}

@Test func failedNetworkReadNeedsANewPairOfSamples() {
  var window = NetworkWindow()
  let first = ["app": Pair(incoming: 30, outgoing: 1)]
  let next = ["app": Pair(incoming: 60, outgoing: 2)]
  #expect(window.advance(first, at: 1) == nil)
  #expect(window.advance([:], at: 3) == nil)
  #expect(window.advance(next, at: 5) == nil)
  let baseline = window.advance(next, at: 7)
  #expect(baseline?.counters == next)
  #expect(baseline?.elapsed == 2)
}

private actor CapacityProbe {
  private(set) var starts = 0
  private(set) var cancellations = 0

  func read() async -> Double? {
    starts += 1
    do { try await Task.sleep(for: .seconds(10)) }
    catch { cancellations += 1 }
    return 99
  }
}

@Test func capacityReadIsSingleFlightAndCancellable() async throws {
  let probe = CapacityProbe()
  let sampler = Sampler { await probe.read() }
  for _ in 0..<10 { await sampler.refreshCapacityIfNeeded() }
  for _ in 0..<100 where await probe.starts == 0 { try await Task.sleep(for: .milliseconds(5)) }
  await sampler.pause()
  #expect(await probe.starts == 1)
  #expect(await probe.cancellations == 1)
  await sampler.refreshCapacityIfNeeded()
  for _ in 0..<100 where await probe.starts < 2 { try await Task.sleep(for: .milliseconds(5)) }
  await sampler.pause()
  #expect(await probe.starts == 2)
  #expect(await probe.cancellations == 2)
}

@Test @MainActor func staleSideOfSameMetricCannotDismissNewPresentation() async {
  var delays = [Duration]()
  let rows = RowFeedback(sleep: { delays.append($0) })
  let cpu = SensorsView.list[3]
  rows.select(cpu, instant: true)
  let first = rows.generation
  rows.select(nil, instant: true)
  rows.select(cpu, instant: true)
  rows.side(cpu, inside: false, generation: first)
  rows.visit(.charge, true)
  rows.side(cpu, inside: true, generation: first)
  for _ in 0..<100 where rows.hover != .charge { await Task.yield() }
  #expect(delays == [.milliseconds(32)])
  #expect(rows.hover == .charge)
}

#if DEBUG
  @MainActor @Test func previousConsentCannotPublishLateResponse() async throws {
    let model = Monitor(isolated: true)
    model.current = .network
    model.options.publicIPEnabled = true
    let (stream, pending) = AsyncStream<CheckedContinuation<PublicIP?, Never>>.makeStream()
    model.isolatedIPLookup = { await withCheckedContinuation { pending.yield($0) } }
    let old = try #require(model.refreshPublicIP())
    var responses = stream.makeAsyncIterator()
    let paused = await responses.next()
    model.options.publicIPEnabled = false
    model.options.publicIPEnabled = true
    model.isolatedIPLookup = { PublicIP(ip: "192.0.2.2", country: "FR") }
    await model.refreshPublicIP()?.value
    paused?.resume(returning: PublicIP(ip: "192.0.2.1", country: "DE"))
    pending.finish()
    await old.value
    #expect(model.publicIP?.ip == "192.0.2.2")
    #expect(!model.refreshingIP)
  }
#endif

@Test @MainActor func movingSensorWaitsOnceAndClickBypassesWait() async {
  var waits = [Duration]()
  var y: CGFloat = 120
  let instant = ContinuousClock.now
  let rows = RowFeedback(now: { instant }) { waits.append($0) }
  rows.sensorPointerY = { y }
  rows.select(.charge, instant: true)
  rows.visit(.maximumCapacity, true)
  #expect(rows.light(.maximumCapacity, .line).lit)
  y -= 7
  for _ in 0..<100 where rows.hover != .maximumCapacity { await Task.yield() }
  #expect(rows.hover == .maximumCapacity)
  #expect(waits == [.milliseconds(18), .milliseconds(38)])

  waits.removeAll()
  rows.visit(.cycleCount, true)
  y += 2
  for _ in 0..<100 where rows.hover != .cycleCount { await Task.yield() }
  #expect(rows.hover == .cycleCount)
  #expect(waits == [.milliseconds(32)])
  rows.visit(.charge, true, instant: true)
  #expect(rows.hover == .charge)
  #expect(waits.count == 1)
}

@Test @MainActor func supersededMovingSensorCannotReopenAfterClose() async {
  var y: CGFloat = 100
  var pending: CheckedContinuation<Void, Never>?
  let rows = RowFeedback(sleep: { delay in
    if delay == .milliseconds(38) {
      await withCheckedContinuation { pending = $0 }
    }
  })
  rows.sensorPointerY = { y }
  rows.select(.charge, instant: true)
  rows.visit(.cycleCount, true)
  y += 8
  for _ in 0..<100 where pending == nil { await Task.yield() }
  #expect(pending != nil)
  rows.select(nil, instant: true)
  pending?.resume()
  for _ in 0..<5 { await Task.yield() }
  #expect(rows.hover == nil)
  #expect(!rows.light(.cycleCount, .line).lit)
}

@Test @MainActor func sensorSweepRecoversAfterAPause() async {
  var instant = ContinuousClock.now
  var waits = [Duration]()
  var y: CGFloat = 100
  let rows = RowFeedback(now: { instant }) { waits.append($0) }
  rows.sensorPointerY = { y }
  rows.select(.charge, instant: true)
  rows.visit(.maximumCapacity, true)
  y += 2
  for _ in 0..<100 where rows.hover != .maximumCapacity { await Task.yield() }
  #expect(waits == [.milliseconds(18)])

  instant += .milliseconds(42)
  rows.visit(.cycleCount, true)
  y += 5
  for _ in 0..<100 where rows.hover != .cycleCount { await Task.yield() }
  #expect(waits.suffix(2) == [.milliseconds(32), .milliseconds(24)])

  instant += .milliseconds(80)
  rows.visit(.charge, true)
  for _ in 0..<100 where rows.hover != .charge { await Task.yield() }
  #expect(waits.last == .milliseconds(18))
  #expect(rows.hover == .charge)
}
