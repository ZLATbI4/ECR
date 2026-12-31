import Foundation

struct Point: Codable, Sendable {
  var time: Date
  var values: SampleValues
  var n = 1
  // Old points omit this field. Complete readings use the bucket count.
  private var counts: [String: Int]?

  init(time: Date, values: Values) {
    self.time = time
    self.values = SampleValues(values)
  }

  fileprivate var valid: Bool {
    guard (Date.distantPast...Date.distantFuture).contains(time), time.timeIntervalSince1970.isFinite, (1...1_000_000).contains(n),
      counts?.allSatisfy({ (1...n).contains($0.value) && values[$0.key] != nil }) != false
    else { return false }
    var finite = true
    values.forEach { _, value in if !value.isFinite { finite = false } }
    return finite
  }

  mutating func add(_ other: Point) {
    n += 1
    values.aggregate(other.values, count: n, counts: &counts)
  }
}

enum Period: String, CaseIterable, Identifiable {
  case hour = "1 Hour"
  case day = "24 Hours"
  case week = "7 Days"
  case month = "30 Days"
  var id: Self { self }
  var seconds: Double {
    switch self {
    case .hour: 3600
    case .day: 86400
    case .week: 604800
    case .month: 2_592_000
    }
  }
}

struct History: Codable, Sendable {
  var recent: [Point] = []
  var minutes: [Point] = []
  var hours: [Point] = []
  var traffic = [Date: [String: Pair]]()
  static let ratePlotCapacity = 150
  private(set) var live: [Point] = []
  var session = [String: Pair]()
  var peaks = [String: Pair]()
  private(set) var revision: UInt64 = 0
  private var lastRecorded: Date?
  private enum CodingKeys: CodingKey { case recent, minutes, hours, traffic, lastRecorded }
  static let url = URL.applicationSupportDirectory.appending(path: "ECR/history.plist")

  // Explicit fixtures never fall through to a personal migration source.
  static func load(from file: URL, at now: Date = .now) -> History {
    (try? decode(file).retained(at: now)) ?? History()
  }

  static func restore(from file: URL, at now: Date = .now, fallback: () throws -> History) throws -> History {
    let stored: History
    do { stored = try decode(file) }
    catch CocoaError.fileReadNoSuchFile { stored = try fallback() }
    catch is DecodingError {
      // Preserve the original before allowing the next atomic save. If copying
      // fails, the caller must disable persistence for this session.
      try FileManager.default.copyItem(at: file, to: file.appendingPathExtension(UUID().uuidString + ".backup"))
      return History()
    }
    return stored.retained(at: now)
  }

  static func load() throws -> History {
    try restore(from: url) {
      let previous = URL.applicationSupportDirectory.appending(path: "Pulse/history.plist")
      do { return try decode(previous) }
      catch CocoaError.fileReadNoSuchFile { return Legacy.load() }
    }
  }

  private static func decode(_ file: URL) throws -> History {
    let data = try Data(contentsOf: file)
    let h = try PropertyListDecoder().decode(Self.self, from: data)
    func valid(_ series: [Point], limit: Int) -> Bool {
      series.count <= limit && series.allSatisfy(\.valid) &&
        zip(series, series.dropFirst()).allSatisfy { $0.time < $1.time }
    }
    guard h.lastRecorded.map({ (Date.distantPast...Date.distantFuture).contains($0) && $0.timeIntervalSince1970.isFinite }) != false,
      valid(h.recent, limit: 601), valid(h.minutes, limit: 1441),
      valid(h.hours, limit: 721), h.traffic.count <= 32,
      h.traffic.allSatisfy({ date, rows in
        (Date.distantPast...Date.distantFuture).contains(date) && date.timeIntervalSince1970.isFinite && rows.values.allSatisfy {
          $0.incoming.isFinite && $0.outgoing.isFinite && $0.incoming >= 0 && $0.outgoing >= 0
        }
      })
    else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid history")) }
    return h
  }

  func save(to file: URL = url, at now: Date = .now) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(retained(at: now)).write(to: file, options: .atomic)
  }

  // Validate the original file before trimming. Check again at write time in
  // case a queued snapshot aged while the Mac was asleep.
  private func retained(at now: Date) -> History {
    var copy = self
    copy.pruneSamples(at: now)
    copy.pruneTraffic(through: Calendar.current.startOfDay(for: now))
    return copy
  }

  private mutating func pruneSamples(at now: Date) {
    let cutoff = now.addingTimeInterval(-Period.month.seconds)
    func trim(_ points: inout [Point]) {
      guard let first = points.first, first.time < cutoff else { return }
      points.removeFirst(points.prefix { $0.time < cutoff }.count)
    }
    trim(&recent)
    trim(&minutes)
    trim(&hours)
    trim(&live)
    if let lastRecorded, lastRecorded < cutoff { self.lastRecorded = nil }
  }

  private static func firstDay(of days: Int, through today: Date) -> Date {
    Calendar.current.date(byAdding: .day, value: 1 - days, to: today) ?? today
  }

  private mutating func pruneTraffic(through today: Date) {
    guard !traffic.isEmpty else { return }
    let start = Self.firstDay(of: 30, through: today)
    traffic = traffic.filter { $0.key >= start }
    // Preserve the original file limit even after clock or time zone changes.
    while traffic.count > 32, let oldest = traffic.keys.min() {
      traffic.removeValue(forKey: oldest)
    }
  }

  static func append(_ p: Point, to series: inout [Point], bucket: Double, limit: Int) {
    let time = floor(p.time.timeIntervalSince1970 / bucket) * bucket
    let start = Date(timeIntervalSince1970: time)
    if series.last?.time == start {
      series[series.count - 1].add(p)
    } else {
      if let last = series.last, last.time > start { series.removeAll { $0.time >= start } }
      var bucket = p
      bucket.time = start
      series.append(bucket)
      if series.count > limit { series.removeFirst(series.count - limit) }
    }
  }

  mutating func record(_ s: Snapshot) {
    let day = Calendar.current.startOfDay(for: s.date)
    var v = ["ram": s.memory.percent]
    v[Metric.charge.id] = s.battery.charge
    v[Metric.maximumCapacity.id] = s.battery.maximum
    v[Metric.cycleCount.id] = s.battery.cycles
    let m = s.memory
    v["pressure"] = m.pressurePercent
    v["apps"] = m.apps
    v["cached"] = m.cached
    v["free"] = m.free
    v["used"] = m.used
    v["pageIn"] = s.pages.incoming
    v["pageOut"] = s.pages.outgoing
    for key in ["wired", "active", "compressed", "swap"] { v[key] = m.raw[key] }
    for key in SampleValues.thermal {
      v["t" + key] = s.thermal[key]
    }
    for (id, step) in s.steps {
      traffic[day, default: [:]][id, default: Pair()] = (traffic[day]?[id] ?? Pair()) + step
      session[id] = (session[id] ?? Pair()) + step
    }
    for id in [""] + s.rates.keys {
      let rate = Snapshot.sum(s.rates, id)
      v["down" + id] = rate.incoming
      v["up" + id] = rate.outgoing
      peaks[id] = Pair(
        incoming: max(peaks[id]?.incoming ?? 0, rate.incoming),
        outgoing: max(peaks[id]?.outgoing ?? 0, rate.outgoing))
    }
    if (lastRecorded ?? .distantPast) < day || traffic.count > 32 {
      pruneTraffic(through: day)
    }
    revision &+= 1
    append(Point(time: s.date, values: v))
    pruneSamples(at: s.date)
  }

  private mutating func append(_ point: Point) {
    if let lastRecorded, point.time < lastRecorded {
      // An aggregate cannot be split at a rollback. Discard the affected
      // partial bucket as well as later buckets, even inside the same six seconds.
      let time = point.time.timeIntervalSince1970
      recent.removeAll { $0.time.timeIntervalSince1970 >= floor(time / 6) * 6 }
      minutes.removeAll { $0.time.timeIntervalSince1970 >= floor(time / 60) * 60 }
      hours.removeAll { $0.time.timeIntervalSince1970 >= floor(time / 3600) * 3600 }
    }
    lastRecorded = point.time
    Self.append(point, to: &recent, bucket: 6, limit: 601)
    Self.append(point, to: &minutes, bucket: 60, limit: 1441)
    Self.append(point, to: &hours, bucket: 3600, limit: 721)

    if let last = live.last, last.time > point.time {
      live.removeAll { $0.time >= point.time }
    }
    live.append(point)
    if live.count > Self.ratePlotCapacity { live.removeFirst() }
  }

  // The live tail already holds every startup sample. Merge it once without
  // replaying fan state, traffic deltas or a user's session reset.
  mutating func prepend(_ stored: History) {
    var merged = stored
    merged.live.removeAll()
    for point in live { merged.append(point) }
    for (day, totals) in traffic {
      merged.traffic[day, default: [:]].merge(totals, uniquingKeysWith: +)
    }
    if let now = live.last?.time { merged = merged.retained(at: now) }
    merged.session = session
    merged.peaks = peaks
    merged.revision = revision
    self = merged
  }

  func totals(days: Int, id: String, now: Date) -> Pair {
    let today = Calendar.current.startOfDay(for: now)
    let start = Self.firstDay(of: days, through: today)
    return traffic.filter { $0.key >= start && $0.key <= today }.values.reduce(Pair()) {
      $0 + Snapshot.sum($1, id)
    }
  }

  func series(_ period: Period, now: Date) -> ArraySlice<Point> {
    let source = switch period {
    case .hour: recent
    case .day: minutes
    case .week, .month: hours
    }
    // Buckets are chronological. Slice directly instead of copying every point per hover.
    let start = now.addingTimeInterval(-period.seconds)
    var low = 0
    var high = source.count
    while low < high {
      let mid = (low + high) / 2
      if source[mid].time < start { low = mid + 1 } else { high = mid }
    }
    high = source.count
    while high > low && source[high - 1].time > now { high -= 1 }
    return source[low..<high]
  }
}
