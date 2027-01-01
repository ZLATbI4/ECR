import AppKit
import MacStats
import ServiceManagement

@MainActor @Observable final class Fans {
  enum Profile: String, CaseIterable {
    case system = "System Controlled"
    case rules = "Automatic Fan Rules"
    case medium = "Medium"
    case high = "High"
    case custom = "Custom"
  }

  private static let name = Bundle.main.infoDictionary?["ECRFanService"] as? String
  private let isolated: Bool
  private var service: SMAppService? {
    Self.name.map { .daemon(plistName: $0 + ".plist") }
  }
  private(set) var enabled = false
  private(set) var needsApproval = false
  private(set) var profile = Profile.system
  private(set) var running = Profile.system
  private(set) var busy = false
  private(set) var available = false
  private(set) var single = false
  private(set) var range = 2317.0...6800.0

  private(set) var invalidHardware = false

  func configure(_ snapshot: Snapshot) {
    let t = snapshot.thermal
    if let count = t["FNum"] {
      let invalid = count == 1 ? snapshot.singleFanRange == nil : count != 2 || (!isolated && t["KnownPair"] != 1)
      invalidHardware = invalid
      if invalid {
        if editing {
          cancelAdjustment()
          profile = running
        }
        available = false
      }
    }
    if !busy && needsRecovery && automatic(snapshot.thermal) { needsRecovery = false }
    guard !busy, !editing, !needsRecovery else { return }
    if invalidHardware {
      available = false
    } else if let limits = snapshot.singleFanRange,
      isolated || snapshot.thermal["hot"] != nil || snapshot.thermal["gpu"] != nil
    {
      single = true
      range = limits
      available = true
    } else if snapshot.fanCount == 2 && (isolated || snapshot.thermal["KnownPair"] == 1) {
      single = false
      range = 2317...6800
      available = true
    }
  }

  func automatic(_ modes: Values) -> Bool {
    modes["F0Md"] == 0 && (single || modes["F1Md"] == 0)
  }

  private var left = 4558.0
  private var right = 4558.0
  private var adjustment: Task<Void, Never>?
  private(set) var editing = false
  private var dragging = false
  private(set) var needsRecovery = false
  private(set) var quitting = false
  var threshold = 70.0
  var resetting: Bool { busy && profile == .system }
  var message = ""
  private var applying = false
  private var pendingChange = false
  private var connectionID = UUID()
  private var connection: NSXPCConnection?
  private var heartbeat: Task<Void, Never>?
  private(set) var revision = 0
  private var lastReply = ContinuousClock.now

  init(isolated: Bool = true) {
    self.isolated = isolated
    enabled = isolated
  }

  #if DEBUG
    func connectFixture(_ endpoint: NSXPCListenerEndpoint) {
      precondition(isolated)
      let link = NSXPCConnection(listenerEndpoint: endpoint)
      attach(link)
    }

    func simulateSetup(_ ready: Bool) {
      precondition(isolated)
      enabled = ready
    }
  #endif

  func refresh() {
    guard !isolated else { return }
    let status = service?.status
    if enabled && status != .enabled && busy { stop() }
    enabled = status == .enabled
    needsApproval = status == .requiresApproval
  }

  func setup() {
    guard !isolated, let service else { return }
    refresh()
    if !enabled && !needsApproval {
      do { try service.register() } catch {
        refresh()
        if !needsApproval {
          message = error.localizedDescription
          return
        }
      }
    }
    refresh()
    message = ""
    if needsApproval { SMAppService.openSystemSettingsLoginItems() }
  }

  var presetRPM: Int {
    if profile == .high { return Int(range.upperBound) }
    return Int((range.lowerBound + range.upperBound) / 2)
  }
  var targets: (left: Int, right: Int) {
    profile == .custom ? (Int(left), Int(right)) : (presetRPM, presetRPM)
  }

  // Keep requested RPM separate from tachometer readings while fans spin up.
  func displayedTargets(_ s: Snapshot) -> (left: Double, right: Double) {
    func rpm(_ index: Int) -> Double {
      let key = "F\(index)"
      let value = s.thermal[key + "Tg"] ?? s.thermal[key + "Ac"] ?? range.lowerBound
      return value.isFinite ? min(range.upperBound, max(range.lowerBound, value.rounded())) : range.lowerBound
    }
    switch profile {
    case .system: return (rpm(0), rpm(1))
    case .custom: return (left, right)
    case .medium, .high, .rules:
      if running == profile && s.thermal["F0Md"] == 1 && (single || s.thermal["F1Md"] == 1)
        && profile == .rules
      {
        return (rpm(0), rpm(1))
      }
      return (Double(presetRPM), Double(presetRPM))
    }
  }

  func adjust(leftFan: Bool, rpm: Double, snapshot: Snapshot) {
    guard !invalidHardware, enabled, !resetting, !quitting, rpm.isFinite else { return }
    let pair = displayedTargets(snapshot)
    let value = min(range.upperBound, max(range.lowerBound, rpm.rounded()))
    left = leftFan ? value : pair.left
    right = leftFan ? pair.right : value
    profile = .custom
    editing = true
    adjustment?.cancel()
    guard !dragging else { return }
    // Keyboard and accessibility adjustments can arrive without a drag-end event.
    adjustment = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
      self?.commitAdjustment()
    }
  }

  func sliderEditing(_ active: Bool) {
    dragging = active
    if active { adjustment?.cancel() } else { commitAdjustment() }
  }

  func commitAdjustment() {
    guard editing && profile == .custom else { return }
    start()
  }

  private func cancelAdjustment() {
    adjustment?.cancel()
    adjustment = nil
    editing = false
    dragging = false
  }

  func prepareForQuit() {
    quitting = true
    stop()
  }

  func cancelQuit() { quitting = false }

  func checkedProfile(_ snapshot: Snapshot) -> Profile? {
    if profile == .custom { return nil }
    if profile == .system && (busy || needsRecovery || !automatic(snapshot.thermal)) { return nil }
    return profile
  }

  func label(_ s: Snapshot) -> String {
    if resetting { return "Restoring…" }
    if editing { return "Custom" }
    if busy && running != profile { return "Applying…" }
    guard let a = s.thermal["F0Md"], let b = single ? a : s.thermal["F1Md"] else { return "Unavailable" }
    if a == 0 && b == 0 { return Profile.system.rawValue }
    if running != .system && a == 1 && b == 1 { return running.rawValue }
    if a != b { return a == 1 ? "Left manual" : "Right manual" }
    return "Manual"
  }

  func select(_ choice: Profile) {
    if choice == .system {
      stop()
      return
    }
    guard !invalidHardware, choice != .custom, enabled, !resetting, !quitting else { return }
    profile = choice
    start()
  }

  func start() {
    guard !invalidHardware, enabled, profile != .system, !quitting else { return }
    cancelAdjustment()
    // Only keep the newest change while the service confirms a transition.
    if applying {
      pendingChange = true
      return
    }
    needsRecovery = true
    revision += 1
    let token = revision
    busy = true
    message = ""
    lastReply = .now
    if isolated && connection == nil {
      running = profile
      return
    }
    guard let proxy = remote() else {
      failed()
      return
    }
    let choice = profile
    applying = true
    proxy.apply(
      Int32(targets.left), right: single ? 0 : Int32(targets.right),
      threshold: profile == .rules ? Int32(threshold) : 0, seconds: -1
    ) { @Sendable [weak self] code in
      Task { @MainActor in
        guard let self, self.revision == token else { return }
        self.applying = false
        self.receive(code, token: token, choice: choice)
        if self.pendingChange {
          self.pendingChange = false
          if !self.editing { self.start() }
        }
      }
    }
    watch(token)
  }

  func stop(onRestored: (@MainActor @Sendable () -> Void)? = nil) {
    cancelAdjustment()
    guard !resetting else { return }
    pendingChange = false
    applying = false
    profile = .system
    running = .system
    revision += 1
    guard busy || (needsRecovery && enabled) else {
      onRestored?()
      return
    }
    busy = true
    lastReply = .now
    let token = revision
    message = "Restoring system control…"
    if isolated && connection == nil {
      busy = false
      needsRecovery = false
      message = "System control restored."
      onRestored?()
      return
    }
    guard let proxy = remote() else {
      failed()
      return
    }
    proxy.reset { @Sendable [weak self] code in
      Task { @MainActor in
        guard let self, self.revision == token else { return }
        self.receive(code, token: token, choice: .system)
        if code == 0 || code == 8 { onRestored?() }
      }
    }
    watch(token, resetting: true)
  }

  private func watch(_ token: Int, resetting: Bool = false) {
    heartbeat?.cancel()
    heartbeat = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        guard let self, token == revision else { return }
        if lastReply.duration(to: .now) >= .seconds(8) {
          failed()
          return
        }
        if resetting { continue }
        sendHeartbeat(token)
      }
    }
  }

  private func sendHeartbeat(_ token: Int) {
    remote()?.heartbeat { @Sendable [weak self] code in
      Task { @MainActor in self?.receive(code, token: token, choice: nil) }
    }
  }

  // Anonymous test connections follow the same interruption and invalidation path.
  private func attach(_ link: NSXPCConnection) {
    link.remoteObjectInterface = NSXPCInterface(with: ECRFanService.self)
    let id = UUID()
    connectionID = id
    let lost: @Sendable () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self, self.connection != nil, self.connectionID == id else { return }
        self.failed()
      }
    }
    link.invalidationHandler = lost
    link.interruptionHandler = lost
    connection = link
    link.resume()
  }

  private func remote() -> ECRFanService? {
    if connection == nil {
      guard !isolated, let name = Self.name, let team = Bundle.main.infoDictionary?["ECRSigningTeam"] as? String else {
        return nil
      }
      let link = NSXPCConnection(machServiceName: name, options: .privileged)
      link.setCodeSigningRequirement(
        "anchor apple generic and identifier \"\(name)\" and certificate leaf[subject.OU] = \"\(team)\""
      )
      attach(link)
    }
    return connection?.remoteObjectProxy as? ECRFanService
  }

  private func failed() {
    finish()
    refresh()
    message = "Fan service disconnected. Check fan mode."
  }

  private func receive(_ code: Int32, token: Int, choice: Profile?) {
    guard token == revision else { return }
    lastReply = .now
    if code == 100 {
      if let choice { running = choice }
      return
    }
    finish()
    needsRecovery = [11, 12, 21, 22, 23].contains(code)
    switch code {
    case 0: message = "System control restored."
    case 6: message = "Fan mode or speed limits conflict. Check other fan controllers."
    case 7: message = "Could not verify the current fan target. Wait for the speed to settle and retry."
    case 8: message = "Thermal limit or missing sensor. System control restored."
    case 11, 21, 22, 23:
      let side = single ? "Fan" : code == 21 ? "Left fan" : code == 22 ? "Right fan" : "Fan pair"
      message = "\(side) did not confirm the request. Override stopped."
    case 12: message = "Could not verify automatic mode. Check cooling immediately."
    default: message = "Boost refused (\(code)). Check fan mode and other controllers."
    }
  }

  private func finish() {
    applying = false
    pendingChange = false
    cancelAdjustment()
    revision += 1
    heartbeat?.cancel()
    connection?.invalidate()
    connection = nil
    busy = false
    running = .system
    profile = .system
  }
}
