import AppKit

// Creating a global monitor opens a SkyLight connection. After rapid toggles
// the system keeps connection backtraces even after removeMonitor. Bridge only
// the beginning of a quick reopen with counts, then use event delivery as usual.
@MainActor final class OutsideClicks {
  typealias Handler = @MainActor () -> Void
  private let count: () -> UInt32
  private let install: (@escaping Handler) -> Handler?
  private let sleep: @MainActor (Duration) async throws -> Void
  private var remove: Handler?
  private var pending: Task<Void, Never>?
  private var lastClose: ContinuousClock.Instant?
  private var handler: Handler?
  #if DEBUG
    private(set) var registrations = 0
  #endif
  var active: Bool { pending != nil || remove != nil }

  init(
    count: @escaping () -> UInt32 = {
      CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
        &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
        &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .otherMouseDown)
    },
    install: @escaping (@escaping Handler) -> Handler? = { action in
      guard let token = NSEvent.addGlobalMonitorForEvents(
        matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { _ in action() })
      else { return nil }
      return { NSEvent.removeMonitor(token) }
    },
    sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.count = count
    self.install = install
    self.sleep = sleep
  }

  func start(_ action: @escaping Handler) {
    guard !active else { return }
    handler = action
    guard let lastClose, ContinuousClock.now - lastClose < .seconds(1) else {
      arm()
      return
    }
    let baseline = count()
    guard baseline != 0 else { arm(); return }
    pending = Task { [weak self, sleep] in
      for _ in 0..<3 {
        do { try await sleep(.milliseconds(40)) } catch { return }
        guard let self, !Task.isCancelled else { return }
        if self.count() != baseline {
          // A local mouse-down can still be queued. Let its AppKit monitor
          // claim the click before treating it as an outside dismissal.
          do { try await sleep(.milliseconds(20)) } catch { return }
          guard !Task.isCancelled else { return }
          action()
          if !Task.isCancelled { self.arm() }
          return
        }
      }
      guard !Task.isCancelled else { return }
      self?.arm()
    }
  }

  func localMouseDown() {
    // A second click on the status button can synchronously close the panel.
    // Rebase the count without opening a connection just to tear it down.
    guard let pending, let handler else { return }
    pending.cancel()
    self.pending = nil
    start(handler)
  }

  private func arm() {
    pending?.cancel()
    pending = nil
    if let handler, remove == nil {
      remove = install(handler)
      #if DEBUG
        if remove != nil { registrations += 1 }
      #endif
    }
  }

  func stop() {
    if active { lastClose = .now }
    pending?.cancel()
    pending = nil
    remove?()
    remove = nil
    handler = nil
  }
}
