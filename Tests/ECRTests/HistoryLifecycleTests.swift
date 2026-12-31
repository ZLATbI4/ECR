import Foundation
import SQLite3
import Synchronization
import Testing

@testable import ECR

@Test func sparseHistoryExpiresOnDiskAfterLongGap() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  var history = History()
  var sample = Snapshot()
  let end = Date(timeIntervalSince1970: 1_800_000_000)
  sample.date = end.addingTimeInterval(-45 * 86400)
  sample.steps = ["en0": Pair(incoming: 40)]
  sample.rates = ["en0": Pair(incoming: 8)]
  history.record(sample)
  sample.date = end
  sample.steps = [:]
  sample.rates = [:]
  history.record(sample)
  try history.save(to: file, at: end)

  // Read the actual payload, bypassing filtering at load and on the chart.
  let saved = try PropertyListDecoder().decode(History.self, from: Data(contentsOf: file))
  #expect(saved.recent.map(\.time) == [end])
  #expect(saved.minutes.map(\.time) == [end])
  #expect(saved.hours.map(\.time) == [end])
  #expect(saved.traffic.isEmpty)
  #expect(history.live.map(\.time) == [end])
  #expect(history.session["en0"]?.incoming == 40)
  #expect(history.peaks["en0"]?.incoming == 8)
}

@Test func historyRetainsExactMonthBoundaryUntilNextSample() {
  let end = Date(timeIntervalSince1970: 1_800_000_000)
  let cutoff = end.addingTimeInterval(-30 * 86400)
  var history = History()
  var sample = Snapshot()
  for date in [cutoff.addingTimeInterval(-3600), cutoff, end] {
    sample.date = date
    history.record(sample)
  }
  #expect(history.hours.map(\.time) == [cutoff, end])
  sample.date.addTimeInterval(1)
  history.record(sample)
  #expect(history.hours.map(\.time) == [end])
  #expect(history.hours.last?.n == 2)
}

@Test func fullMonthlyHistoryRoundTripsAtTheHour() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  var history = History()
  var sample = Snapshot()
  for hour in (0...720).reversed() {
    sample.date = now.addingTimeInterval(-Double(hour * 3600))
    history.record(sample)
  }
  try history.save(to: file, at: now)
  #expect(History.load(from: file, at: now).hours.count == 721)
  #expect(History.load(from: file, at: now.addingTimeInterval(1)).hours.count == 720)
}

@Test func historyExpiresOnRestoreMigrationAndStartupMerge() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let cutoff = now.addingTimeInterval(-30 * 86400)
  var old = History()
  var sample = Snapshot()
  sample.steps = ["en0": Pair(incoming: 20)]
  for date in [cutoff.addingTimeInterval(-3600), cutoff] {
    sample.date = date
    old.record(sample)
  }
  let migrated = try History.restore(from: file, at: now) { old }
  #expect(migrated.hours.map(\.time) == [cutoff])
  try old.save(to: file, at: cutoff)
  let restored = try History.restore(from: file, at: now) {
    Issue.record("Unexpected migration")
    return History()
  }
  #expect(restored.recent.map(\.time) == [cutoff])
  #expect(restored.minutes.map(\.time) == [cutoff])
  #expect(restored.hours.map(\.time) == [cutoff])
  #expect(restored.traffic.isEmpty)

  var startup = History()
  sample.date = now.addingTimeInterval(1)
  sample.steps = ["en0": Pair(incoming: 7)]
  startup.record(sample)
  startup.prepend(restored)
  #expect(startup.hours.map(\.time) == [now])
  #expect(startup.session["en0"]?.incoming == 7)
  #expect(startup.totals(days: 30, id: "", now: sample.date).incoming == 7)
}

@Test func historyPrunesLegacyTrafficByCalendarDay() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let calendar = Calendar.current
  let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_793_750_400))
  var old = History()
  for offset in 0..<32 {
    let day = try #require(calendar.date(byAdding: .day, value: -offset, to: today))
    old.traffic[day] = ["en0": Pair(incoming: 1)]
  }
  try PropertyListEncoder().encode(old).write(to: file)
  var history = History.load(from: file, at: today)
  #expect(history.traffic.count == 30)
  #expect(history.totals(days: 30, id: "", now: today).incoming == 30)
  #expect(history.totals(days: 7, id: "", now: today).incoming == 7)
  var sample = Snapshot()
  sample.date = today
  history.record(sample)
  sample.date = try #require(calendar.date(byAdding: .day, value: 1, to: today))
  history.record(sample)
  #expect(history.traffic.count == 29)
  #expect(history.totals(days: 1, id: "", now: sample.date) == Pair())
}

@Test func delayedHistorySavePrunesWithoutAnotherSample() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  var history = History()
  var sample = Snapshot()
  sample.steps = ["en0": Pair(incoming: 12)]
  sample.date = Date(timeIntervalSince1970: 1_800_000_000)
  history.record(sample)
  try history.save(to: file, at: sample.date.addingTimeInterval(30 * 86400 + 1))
  let saved = try PropertyListDecoder().decode(History.self, from: Data(contentsOf: file))
  #expect(saved.hours.isEmpty)
  #expect(saved.traffic.isEmpty)
  #expect(history.hours.count == 1)
}

@Test @MainActor func startupMergesOnceAndPreservesLiveSelection() async {
  var old = Snapshot()
  old.date = .now.addingTimeInterval(-90)
  old.thermal = ["Tp01": 40, "Tp05": 58]
  old.steps = ["en0": Pair(incoming: 300)]
  var stored = History()
  stored.record(old)
  let m = Monitor(isolated: true)
  m.current = .sensors
  let loading = m.restoreHistory { [stored] in stored }
  var s = Snapshot()
  s.thermal = ["Tp01": 66]
  s.steps = ["en0": Pair(incoming: 40)]
  m.ingest(s)
  m.resetSession()
  s.steps = ["en0": Pair(incoming: 2)]
  s.date.addTimeInterval(1)
  m.ingest(s)
  let sleeping = m.readings.readout("Tp05", latest: m.latest)
  #expect(sleeping.value == nil)
  await loading.value
  #expect(sleeping.value == 58 && sleeping.stale)
  #expect(m.latest["Tp01"] == 66)
  #expect(m.history.session["en0"]?.incoming == 2)
  #expect(m.history.totals(days: 2, id: "", now: s.date).incoming == 342)
  #expect(m.history.live.count == 2)
  #expect(m.history.recent.reduce(0) { $0 + $1.n } == 3)
}

@Test @MainActor func startupIgnoresFutureAndExpiredValues() async {
  let now = Date.now
  var stored = History()
  stored.recent = [
    Point(time: now.addingTimeInterval(-610), values: ["tTp01": 66]),
    Point(time: now.addingTimeInterval(60), values: ["tTp05": 77]),
  ]
  let monitor = Monitor(isolated: true)
  await monitor.restoreHistory { [stored] in stored }.value
  #expect(monitor.latest.isEmpty)
}

@Test func sameBucketRollbackAfterRestart() throws {
  var h = History()
  var s = Snapshot()
  s.date = Date(timeIntervalSince1970: 1_800_000_004)
  s.thermal["cpu"] = 100
  h.record(s)
  let data = try PropertyListEncoder().encode(h)
  h = try PropertyListDecoder().decode(History.self, from: data)
  s.date.addTimeInterval(-1)
  s.thermal["cpu"] = 50
  h.record(s)
  for series in [h.recent, h.minutes, h.hours] {
    #expect(series.count == 1)
    #expect(series[0].values["tcpu"] == 50)
    #expect(series[0].n == 1)
  }
}

@Test @MainActor func blockedWriterCoalescesAndFlushHasABound() async {
  let writes = Mutex<[UInt64]>([])
  let writer = HistoryWriter { history in
    if history.revision == 1 { Thread.sleep(forTimeInterval: 0.15) }
    writes.withLock { $0.append(history.revision) }
  }
  var h = History()
  for _ in 1...4 {
    h.record(Snapshot())
    writer.submit(h) { Issue.record("Unexpected write failure") }
  }
  #expect(await writer.flush(h, until: .now + .milliseconds(10)) == false)
  #expect(await writer.flush(h))
  #expect(await writer.flush(h))
  let generations = writes.withLock { $0 }
  #expect(generations == [1, 4])
}

@Test func malformedAndOversizedHistoryFixtures() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  try Data("broken".utf8).write(to: file)
  #expect(History.load(from: file).recent.isEmpty)
  let point = Point(time: .now, values: ["tcpu": 66])
  var h = History()
  h.recent = [point, point]
  try PropertyListEncoder().encode(h).write(to: file)
  #expect(History.load(from: file).recent.isEmpty)
  h.recent = (0..<602).map { Point(time: Date(timeIntervalSince1970: Double(6 * $0)), values: [:]) }
  try PropertyListEncoder().encode(h).write(to: file)
  #expect(History.load(from: file, at: Date(timeIntervalSince1970: 3606)).recent.isEmpty)
}

@Test func legacyImportIsReadOnlyAndRejectsInvalidTimes() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  var db: OpaquePointer?
  try #require(sqlite3_open(file.path, &db) == SQLITE_OK)
  let sql = """
    CREATE TABLE hour_sensorhistory(time REAL, uuid TEXT, value REAL, type INTEGER);
    INSERT INTO hour_sensorhistory VALUES
      (1799999999, 'Tp01', 48, 0), (1e300, 'Tp01', 95, 0),
      (1800000060, 'Tp01', 91, 0), (1799999998, 'Tp05', NULL, 0),
      (1799999998, 'F0Ac', 'malformed', 2);
    CREATE TABLE hour_memoryhistory(time REAL, wired REAL, active REAL, inactive REAL, free REAL,
      swapused REAL, total REAL, compressed REAL, pagesinsf REAL, pageoutsf REAL, empty INTEGER);
    INSERT INTO hour_memoryhistory VALUES (1799999999, 0, 3, NULL, 7, NULL, 0, NULL, 0, NULL, 0);
    CREATE TABLE hour_networkhistory(time REAL, download REAL, upload REAL);
    INSERT INTO hour_networkhistory VALUES (1799999999, NULL, 0);
    """
  let status = sqlite3_exec(db, sql, nil, nil, nil)
  sqlite3_close(db)
  try #require(status == SQLITE_OK)
  let before = try Data(contentsOf: file)
  let h = Legacy.load(from: file, at: Date(timeIntervalSince1970: 1_800_000_000))
  #expect(h.recent.count == 1)
  #expect(h.recent.first?.values["tTp01"] == 48)
  for key in ["tTp05", "tF0Ac", "free", "used", "pressure", "compressed", "swap", "pageOut", "down"] {
    #expect(h.recent.first?.values[key] == nil)
  }
  for key in ["wired", "pageIn", "up"] { #expect(h.recent.first?.values[key] == 0) }
  #expect(try Data(contentsOf: file) == before)
}

@Test func persistedSparseSamplesAcrossAllTiers() throws {
  let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  var h = History()
  var sample = Snapshot()
  sample.date = Date(timeIntervalSince1970: 1_800_000_000)
  sample.thermal = ["cpu": 0]
  sample.rates = ["vpn7": Pair(incoming: 10, outgoing: 0)]
  h.record(sample)
  sample.date.addTimeInterval(1)
  sample.thermal = [:]
  sample.rates = [:]
  h.record(sample)
  try h.save(to: file, at: sample.date)
  h = History.load(from: file, at: sample.date)
  sample.date.addTimeInterval(1)
  sample.thermal = ["cpu": 60, "gpu": 45]
  sample.rates = ["vpn7": Pair(incoming: 20, outgoing: 4)]
  h.record(sample)
  for tier in [h.recent, h.minutes, h.hours] {
    #expect(tier.count == 1)
    #expect(tier.first?.n == 3)
    #expect(tier.first?.values["tcpu"] == 30)
    #expect(tier.first?.values["tgpu"] == 45)
    #expect(tier.first?.values["downvpn7"] == 15)
    #expect(tier.first?.values["upvpn7"] == 2)
  }
}
