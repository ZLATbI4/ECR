import Foundation
import Observation

// Lines have a fixed catalog of metric IDs. Dynamic interface IDs only use
// the trace and rate controls, which have no stored background.
enum HoverSource: Hashable {
  case line, breakdown, bar, rate, trace
}

@Observable @MainActor final class RowLight {
  var lit = false
}

@MainActor protocol TemperatureHighlighting: AnyObject {
  func show(_ id: String?)
}

@MainActor final class RowFeedback {
  weak var temperatureHighlight: (any TemperatureHighlighting)?
  private(set) var highlightedID: String?
  struct Target: Equatable {
    let metric: Metric
    let source: HoverSource
  }
  private var lights: [String: RowLight] = [:]
  private var current: RowLight?
  private var candidate: Target?
  private var committed: Target?
  private var lastSensorEntry: ContinuousClock.Instant?
  private var crossedBeforeDeadline = false
  private var delay: Task<Void, Never>?
  private(set) var hover: Metric?
  private(set) var generation: UInt64 = 0
  var onChange: ((Metric?) -> Void)?
  var onResume: (() -> Void)?
  var switchingLines: Bool {
    guard let hover, hover != .fans, delay != nil else { return false }
    // AppKit can deliver an exit and the next entry on separate turns.
    // The side handoff resumes the chart if the pointer goes there instead.
    guard let candidate else { return committed?.source == .line }
    return candidate.source == .line && candidate.metric != .fans && candidate.metric != hover
  }
  #if DEBUG
    var markerPlaced: ((String) -> Void)?
  #endif
  var sensorPointerY: (() -> CGFloat?)?
  var distanceToFanPanel: (() -> CGFloat?)?
  private let now: () -> ContinuousClock.Instant
  private let sleep: @MainActor (Duration) async throws -> Void

  init(now: @escaping () -> ContinuousClock.Instant = { .now },
       sleep: @escaping @MainActor (Duration) async throws -> Void = { duration in
    // Only the short, visible settle interval is sensitive to timer coalescing.
    try await Task.sleep(for: duration, tolerance: duration <= .milliseconds(38) ? .milliseconds(1) : nil)
  }) {
    self.now = now
    self.sleep = sleep
  }

  func light(_ metric: Metric, _ source: HoverSource) -> RowLight {
    let key = source == .breakdown ? "breakdown." + metric.id : metric.id
    if let light = lights[key] { return light }
    let light = RowLight()
    lights[key] = light
    return light
  }

  private func highlight(_ target: Target?) {
    let next = target.flatMap { t in
      t.source == .line || t.source == .breakdown ? light(t.metric, t.source) : nil
    }
    guard current !== next else { return }
    current?.lit = false
    current = next
    next?.lit = true
    highlightedID = target?.source == .line ? target?.metric.id : nil
    temperatureHighlight?.show(highlightedID)
    #if DEBUG
      if let highlightedID { markerPlaced?(highlightedID) }
    #endif
  }

  private func commit(_ metric: Metric?) {
    committed = metric.map { m in
      if let candidate, candidate.metric == m { return candidate }
      return Target(metric: m, source: .line)
    }
    highlight(committed)
    guard metric != hover else {
      if metric != nil { onResume?() }
      return
    }
    generation &+= 1
    hover = metric
    onChange?(metric)
  }

  func select(_ metric: Metric?, instant: Bool = false) {
    hold()
    if instant {
      lastSensorEntry = nil
      crossedBeforeDeadline = false
      if candidate?.metric != metric { candidate = nil }
      commit(metric)
      return
    }
    let distance = hover == .fans ? distanceToFanPanel?() : nil
    var wait = metric == nil ? 200 : (distance != nil ? 100 : (hover == nil ? 65 : 32))
    let entryY = wait == 32 && candidate?.source == .line && metric != .fans
      ? sensorPointerY?() : nil
    // Returning through the displayed row still counts as motion, even
    // though that row needs no new chart.
    if entryY != nil {
      let now = now()
      // A short pause at the turn of a fast sweep often precedes another
      // crossing. Protect only that next entry against an early chart swap.
      let gap = lastSensorEntry.map { now - $0 }
      let quiet: Duration = crossedBeforeDeadline ? .milliseconds(400) : .milliseconds(80)
      if gap.map({ $0 >= quiet }) ?? true { wait = 18 }
      crossedBeforeDeadline = gap.map { $0 < .milliseconds(32) } ?? false
      lastSensorEntry = now
    }
    guard metric != hover else {
      if metric != nil { onResume?() }
      return
    }
    delay = Task { [weak self, sleep] in
      var previous = distance
      while true {
        guard !Task.isCancelled else { return }
        do { try await sleep(.milliseconds(wait)) } catch { return }
        guard let self, !Task.isCancelled else { return }
        // Keep the same 56 ms total for a moving pointer on either path.
        if let entryY, let y = self.sensorPointerY?(), abs(y - entryY) >= 5 {
          do { try await sleep(.milliseconds(56 - wait)) } catch { return }
          guard !Task.isCancelled else { return }
        }
        // A diagonal path to a fan button crosses other sensor rows. Let the
        // pointer arrive, but switch normally once it settles on another row.
        guard self.hover == .fans, let current = self.distanceToFanPanel?() else { break }
        if current == 0 { self.delay = nil; return }
        guard let prior = previous, current < prior else { break }
        previous = current
      }
      guard let self, !Task.isCancelled else { return }
      self.delay = nil
      self.commit(metric)
    }
  }

  func visit(_ metric: Metric, _ active: Bool, source: HoverSource = .line, instant: Bool = false) {
    #if DEBUG
      if Sweep.suppressPointer || (Sweep.active && !Sweep.injecting) { Sweep.external += 1; return }
    #endif
    let target = RowFeedback.Target(metric: metric, source: source)
    if active {
      guard instant || candidate != target else { return }
      candidate = target
      highlight(target)
      if hover == metric { committed = target }
      select(metric, instant: instant)
    } else if candidate == target {
      candidate = nil
      if hover == nil { highlight(nil) }
      select(nil)
    }
  }

  func side(_ metric: Metric, inside: Bool, generation event: UInt64? = nil) {
    #if DEBUG
      if Sweep.suppressPointer || Sweep.active { Sweep.external += 1; return }
    #endif
    guard event == nil || event == generation, hover == metric else { return }
    if inside {
      guard candidate == nil || candidate?.metric == metric || distanceToFanPanel?() == 0 else { return }
      candidate = nil
      highlight(committed)
      hold()
      onResume?()
    } else if candidate == nil {
      select(nil)
    }
  }

  func hold() {
    delay?.cancel()
    delay = nil
  }
}
