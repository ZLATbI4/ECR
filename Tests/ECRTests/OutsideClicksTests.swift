import Testing
@testable import ECR

@MainActor private final class ClickProbe {
  var presses: UInt32 = 1
  var installs = 0
  var removals = 0
  var dismissals = 0
  var waits = [Duration]()
  var atWait: ((Duration) -> Void)?

  lazy var observer = OutsideClicks(
    count: { [unowned self] in presses },
    install: { [unowned self] _ in
      installs += 1
      return { [unowned self] in removals += 1 }
    },
    sleep: { [unowned self] delay in
      waits.append(delay)
      atWait?(delay)
    })

  func open() {
    observer.start { [unowned self] in
      dismissals += 1
      observer.stop()
    }
  }

  func reopen() {
    open()
    observer.stop()
    open()
  }
}

@Test @MainActor func rapidCloseCancelsOutsideRegistration() async {
  let probe = ClickProbe()
  probe.reopen()
  probe.observer.localMouseDown()
  probe.observer.stop()
  for _ in 0..<5 { await Task.yield() }
  #expect(probe.installs == 1)
  #expect(probe.removals == 1)
  #expect(!probe.observer.active)
  #expect(probe.dismissals == 0)
}

@Test @MainActor func sustainedReopenInstallsOnce() async {
  let probe = ClickProbe()
  probe.reopen()
  probe.open()
  for _ in 0..<100 where probe.installs < 2 { await Task.yield() }
  #expect(probe.installs == 2)
  #expect(probe.waits == Array(repeating: .milliseconds(40), count: 3))
  probe.observer.stop()
  #expect(probe.removals == 2)
}

@Test @MainActor func outsideClickDuringReopenDismissesOnce() async {
  let probe = ClickProbe()
  probe.reopen()
  probe.presses += 1
  for _ in 0..<100 where probe.dismissals == 0 { await Task.yield() }
  #expect(probe.dismissals == 1)
  #expect(!probe.observer.active)
  #expect(probe.installs == 1)
}

@Test @MainActor func queuedLocalClickDoesNotDismissReopenedPanel() async {
  let probe = ClickProbe()
  probe.atWait = { [weak probe] duration in
    if duration == .milliseconds(20) { probe?.observer.localMouseDown() }
  }
  probe.reopen()
  probe.presses += 1
  for _ in 0..<100 where probe.installs < 2 { await Task.yield() }
  #expect(probe.dismissals == 0)
  #expect(probe.installs == 2)
  probe.observer.stop()
}

@Test @MainActor func unavailableCounterUsesImmediateMonitor() {
  let probe = ClickProbe()
  probe.presses = 0
  probe.reopen()
  #expect(probe.installs == 2)
  probe.observer.stop()
  #expect(probe.removals == 2)
}
