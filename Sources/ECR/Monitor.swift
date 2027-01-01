import AppKit

enum Module: String, CaseIterable, Codable, Identifiable {
  case network = "Network"
  case memory = "Memory"
  case sensors = "Sensors"
  var id: Self { self }
}

struct Options: Codable, Equatable {
  var enabled: Set<Module> = [.network, .memory, .sensors]
  var sensor = "cpu"
  var temperatureUnit = TemperatureUnit.celsius
  var hidden = Set<String>()
  var interface = ""
  var interval = 1
  var combined = false
  var panelTint = PanelTint.ocean
  var transparency = 0.65
  var publicIPEnabled = false
  init() {}

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // Ignore obsolete module names without discarding the remaining preferences.
    if let names = try c.decodeIfPresent([String].self, forKey: .enabled) {
      let supported = Set(names.compactMap(Module.init(rawValue:)))
      if !supported.isEmpty { enabled = supported }
    }
    panelTint = (try? c.decode(PanelTint.self, forKey: .panelTint)) ?? panelTint
    if let value = try? c.decode(Double.self, forKey: .transparency) {
      transparency = min(1, max(0, value))
    }
    sensor = try c.decodeIfPresent(String.self, forKey: .sensor) ?? sensor
    temperatureUnit = (try? c.decode(TemperatureUnit.self, forKey: .temperatureUnit)) ?? .celsius
    hidden = try c.decodeIfPresent(Set<String>.self, forKey: .hidden) ?? hidden
    interface = try c.decodeIfPresent(String.self, forKey: .interface) ?? interface
    if let n = try? c.decode(Int.self, forKey: .interval), [1, 2, 5].contains(n) { interval = n }
    combined = try c.decodeIfPresent(Bool.self, forKey: .combined) ?? combined
    publicIPEnabled = try c.decodeIfPresent(Bool.self, forKey: .publicIPEnabled) ?? false
  }

  static func read() -> Self {
    let current = UserDefaults.standard.data(forKey: "options")
    if let data = current ?? UserDefaults.standard.persistentDomain(
      forName: "local.zlatych.Pulse")?["options"] as? Data,
      let decoded = try? JSONDecoder().decode(Options.self, from: data)
    {
      if current == nil { UserDefaults.standard.set(data, forKey: "options") }
      return decoded
    }
    return Options()
  }
}

enum Unit: String {
  case degrees = "°"
  case watts = " W"
  case volts = " V"
  case amps = " A"
  case rpm = " rpm"
  case percent = "%"
  case bytes, speed, cycles
  func format(_ n: Double, temperature: TemperatureUnit = .celsius, precise: Bool = false) -> String {
    switch self {
    case .speed: return Format.bytes(n, speed: true)
    case .bytes: return Format.bytes(n)
    case .cycles: return Format.number(n)
    case .degrees: return temperature.format(n, precise: precise)
    case .percent: return Format.number(n, precise ? 1 : 0) + rawValue
    case .rpm: return Format.number(n, 0) + rawValue
    default: return Format.number(n, 2) + rawValue
    }
  }
}

enum Format {
  static func number(_ value: Double, _ digits: Int = 0) -> String {
    let text = String(format: "%.*f", digits, value)
    return digits == 0 ? text : text.replacingOccurrences(of: ".", with: ",")
  }
  static func bytes(_ value: Double, speed: Bool = false, compact: Bool = false) -> String {
    let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var n = max(0, value)
    var i = 0
    while (n >= 1024 || (speed && i == 0)) && i < units.count - 1 {
      n /= 1024
      i += 1
    }
    return number(n, compact ? (i > 1 ? 2 : 0) : (speed || i >= 3 ? 2 : 0)) + " " + units[i]
      + (speed ? "/s" : "")
  }
  static func gb(_ value: Double) -> String { number(value / 1_073_741_824, 2) + " GB" }
}

struct Metric: Equatable, Identifiable {
  var id: String
  var title: String
  var unit: Unit
  init(_ id: String, _ title: String, _ unit: Unit) {
    self.id = id
    self.title = title
    self.unit = unit
  }
  static let batteryTemperature = SensorDisplay.battery.metric
  static let charge = Metric("battery", "Battery Charge", .percent)
  static let maximumCapacity = Metric("batteryMaximum", "Maximum Capacity", .percent)
  static let cycleCount = Metric("batteryCycles", "Cycle Count", .cycles)
  static let fans = Metric("fans", "Fans", .rpm)
}

@MainActor @Observable final class Monitor {
  private let isolated: Bool

  private let writeOptions: ((Data) -> Void)?

  init(isolated: Bool = false, optionSink: ((Data) -> Void)? = nil) {
    self.isolated = isolated
    if isolated {
      writeOptions = optionSink
    } else {
      writeOptions = { UserDefaults.standard.set($0, forKey: "options") }
    }
    fans = Fans(isolated: isolated)
    self.options = isolated ? Options() : Options.read()
    rows.onResume = { [weak self] in self?.readings.refreshDetail() }
    rows.onChange = { [weak self] metric in
      guard let self else { return }
      if metric != nil { self.readings.refreshDetail() }
      self.showSide?(metric)
    }
  }

  @ObservationIgnored private var pendingOptions: Task<Void, Never>?

  private func persistOptions() {
    pendingOptions = nil
    if let data = try? JSONEncoder().encode(options) {
      writeOptions?(data)
    }
  }

  func flushOptions() {
    guard let pendingOptions else { return }
    pendingOptions.cancel()
    persistOptions()
  }

  var options: Options {
    didSet {
      guard options != oldValue else { return }
      if writeOptions != nil {
        pendingOptions?.cancel()
        var previous = oldValue
        previous.transparency = options.transparency
        if previous == options {
          pendingOptions = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            self?.persistOptions()
          }
        } else {
          persistOptions()
        }
      }
      if options.enabled != oldValue.enabled || options.combined != oldValue.combined
        || options.sensor != oldValue.sensor || options.temperatureUnit != oldValue.temperatureUnit {
        rebuild?()
      }
      if options.publicIPEnabled != oldValue.publicIPEnabled {
        ipTask?.cancel()
        ipTask = nil
        publicIP = nil
        ipDate = nil
      }
    }
  }
  let readings = PanelReadings()
  var snapshot: Snapshot {
    get { readings.sample }
    set {
      readings.sample = newValue
      if let current, !settings { refreshPanel(current) }
      // Live digits stay current. A chart about to be replaced can consume
      // this revision on commit, or on return to the previous selection.
      if hover != nil && !(current == .sensors && rows.switchingLines) { readings.refreshDetail() }
    }
  }

  func refreshPanel(_ module: Module) {
    readings.refresh(module, latest: latest)
  }

  func resetSession() {
    history.session = [:]
    history.peaks = [:]
    readings.resetSession()
  }

  var showsFanControl: Bool { fans.available || fans.busy || fans.needsRecovery }
  var selectedSensor: String {
    switch options.sensor {
    case "battery" where !readings.choices.battery.present: "cpu"
    case "F1Ac" where readings.choices.fanCount == 1: "F0Ac"
    case "F1Ac", "F0Ac": readings.choices.fanCount == 0 ? "cpu" : options.sensor
    default: options.sensor
    }
  }
  @ObservationIgnored var history = History()
  @ObservationIgnored var latest = Values()
  var period = Period.hour
  var current: Module?
  var settings = false
  let rows = RowFeedback()
  var hover: Metric? { rows.hover }
  var netProcesses: [TaskUsage] = []
  private(set) var publicIP: PublicIP?
  private var ipTask: Task<Void, Never>?
  var refreshingIP: Bool { ipTask != nil }
  var notice = ""
  let updates = Updates()
  let fans: Fans
  var cache = CacheAction()
  @ObservationIgnored var rebuild: (() -> Void)?
  var distanceToFanPanel: (() -> CGFloat?)? {
    get { rows.distanceToFanPanel }
    set { rows.distanceToFanPanel = newValue }
  }
  @ObservationIgnored var showSide: ((Metric?) -> Void)?
  @ObservationIgnored var navigate: ((Module?, Bool) -> Void)?
  @ObservationIgnored var dismiss: (() -> Void)?
  @ObservationIgnored private var sampler = Sampler()
  @ObservationIgnored private var saved = ContinuousClock.now
  @ObservationIgnored private var writable = false
  @ObservationIgnored private var loading: Task<Void, Never>?
  private let writer = HistoryWriter()
  @ObservationIgnored private var ipDate: ContinuousClock.Instant?
  @ObservationIgnored private var networkTasks = NetworkTasks()

  var rate: Pair { Snapshot.sum(snapshot.rates, options.interface) }
  func setHover(_ metric: Metric?, instant: Bool = false) {
    rows.select(metric, instant: instant)
  }

  func hoverRow(_ metric: Metric, _ active: Bool, source: HoverSource = .line, instant: Bool = false) {
    rows.visit(metric, active, source: source, instant: instant)
  }

  func sideHover(_ metric: Metric, inside: Bool, generation: UInt64? = nil) {
    rows.side(metric, inside: inside, generation: generation)
  }

  func hold() { rows.hold() }

  func restoreFansBeforeQuit() async -> Bool {
    fans.prepareForQuit()
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    while fans.busy && ContinuousClock.now < deadline {
      do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
    }
    guard !fans.busy else { return false }
    var consecutive = 0
    for _ in 0..<5 {
      let modes = isolated ? snapshot.thermal : await sampler.fanModes(single: fans.single)
      consecutive = fans.automatic(modes) ? consecutive + 1 : 0
      if consecutive == 3 { return true }
      do { try await Task.sleep(for: .milliseconds(120)) } catch { return false }
    }
    return false
  }

  func resetFans() {
    guard !fans.resetting else { return }
    fans.stop { [weak self] in
      guard let self else { return }
      self.fans.message = "Checking system control…"
      let revision = self.fans.revision
      Task { @MainActor in
        for attempt in 0..<5 {
          if attempt > 0 {
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
          }
          let modes = self.isolated ? self.snapshot.thermal : await self.sampler.fanModes(single: self.fans.single)
          guard revision == self.fans.revision, self.fans.profile == .system else { return }
          for key in ["F0Md", "F1Md"] { self.snapshot.thermal[key] = modes[key] }
          if self.fans.automatic(modes) {
            self.fans.message = ""
            return
          }
        }
        self.fans.message = "System mode not confirmed. Check fan control and other controllers."
      }
    }
  }

  // Loading and sampling start together. Disk writes stay disabled until the
  // persisted tiers and the bounded live tail have been combined.
  @discardableResult
  func restoreHistory(_ load: @escaping @Sendable () throws -> History) -> Task<Void, Never> {
    if let loading { return loading }
    let task = Task { [weak self] in
      defer { self?.loading = nil }
      do {
        let stored = try await Task.detached(priority: .utility, operation: load).value
        guard let self else { return }
        let now = Date.now
        let key = selectedSensor
        let needsTemperature = !key.hasPrefix("F") && snapshot.thermal[key] == nil && latest[key] == nil
        for point in stored.recent.suffix(100).reversed()
          where (0..<600).contains(now.timeIntervalSince(point.time)) {
          point.values.forEach { id, value in
            guard id.hasPrefix("t") else { return }
            let key = String(id.dropFirst())
            if latest[key] == nil { latest[key] = value }
          }
        }
        history.prepend(stored)
        writable = !isolated
        readings.invalidateHistory()
        if needsTemperature && latest[key] != nil { rebuild?() }
        if let current, !settings { refreshPanel(current) }
        if hover != nil { readings.refreshDetail() }
      } catch { self?.notice = "History unavailable. Saving paused for this session." }
    }
    loading = task
    return task
  }

  func run(update: @escaping () -> Void) async {
    if !isolated { restoreHistory(History.load) }
    while !Task.isCancelled {
      if history.live.count == History.ratePlotCapacity, let loading {
        await loading.value
        guard !Task.isCancelled else { return }
      }
      let start = ContinuousClock.now
      let s = await sampler.sample()
      guard !Task.isCancelled else { return }
      ingest(s)
      update()
      if writable && start - saved >= .seconds(60) {
        writer.submit(history) { [weak self] in self?.notice = "Could not save history." }
        saved = start
      }
      refreshPublicIP()
      let period = Duration.seconds(options.interval)
      let deadline = start + period
      try? await Task.sleep(until: deadline > .now ? deadline : .now + period, clock: .continuous)
    }
  }

  var hasUnsavedHistory: Bool { (writable || loading != nil) && !history.live.isEmpty }

  func flushHistory() async -> Bool {
    guard hasUnsavedHistory else { return true }
    let deadline = ContinuousClock.now + .seconds(5)
    while loading != nil {
      guard ContinuousClock.now < deadline else { return false }
      do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
    }
    guard writable else { return false }
    return await writer.flush(history, until: deadline)
  }

  func ingest(_ s: Snapshot) {
    fans.configure(s)
    history.record(s)
    latest.merge(s.thermal) { _, new in new }
    snapshot = s
  }

  private let ranking = MemoryRanking()
  @ObservationIgnored private var rankedAt: ContinuousClock.Instant?
  var memoryProcesses: [TaskUsage] = []
  func trackMemory() async {
    while !Task.isCancelled {
      // Rapid revisits share the displayed top five until their refresh is due.
      if let rankedAt {
        let due = rankedAt + .seconds(options.interval)
        if due > .now {
          do { try await Task.sleep(until: due, clock: .continuous) } catch { return }
        }
      }
      guard !Task.isCancelled else { return }
      let next = await ranking.memoryLeaders()
      guard !Task.isCancelled else { return }
      rankedAt = .now
      memoryProcesses = next
    }
  }

  func pauseSampling() async {
    await sampler.pause()
  }

  func trackNetwork() async {
    var window = NetworkWindow()
    while !Task.isCancelled {
      #if DEBUG
        let next: [String: Pair]
        if isolated, let isolatedCounters { next = await isolatedCounters() }
        else { next = await networkTasks.read() }
      #else
        let next = await networkTasks.read()
      #endif
      guard !Task.isCancelled else { return }
      if let prior = window.advance(next, at: ProcessInfo.processInfo.systemUptime) {
        let rows = await networkTasks.leaders(in: next, since: prior.counters, elapsed: prior.elapsed)
        guard !Task.isCancelled else { return }
        netProcesses = rows
      }
      try? await Task.sleep(for: .seconds(2))
    }
  }

  #if DEBUG
    var isolatedCounters: (() async -> [String: Pair])?
    var isolatedIPLookup: (() async -> PublicIP?)?
  #endif

  @discardableResult
  func refreshPublicIP(force: Bool = false) -> Task<Void, Never>? {
    guard !settings, current == .network, options.publicIPEnabled,
      !refreshingIP, force || ipDate.map({ ContinuousClock.now - $0 > .seconds(300) }) != false
    else { return nil }
    let lookup: () async -> PublicIP?
    if isolated {
      #if DEBUG
        guard let isolatedIPLookup else { return nil }
        lookup = isolatedIPLookup
      #else
        return nil
      #endif
    } else {
      lookup = PublicIP.lookup
    }
    ipTask = Task { [weak self] in
      guard !Task.isCancelled else { return }
      let result = await lookup()
      guard let self, !Task.isCancelled else { return }
      publicIP = result
      ipDate = .now
      ipTask = nil
    }
    return ipTask
  }
}
