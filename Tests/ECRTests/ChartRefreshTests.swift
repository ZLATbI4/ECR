import Observation
import Synchronization
import Testing

@testable import ECR

@Test @MainActor func sensorCrossingDefersOnlyTheOutgoingGraph() {
  let monitor = Monitor(isolated: true)
  monitor.current = .sensors
  let old = SensorsView.list[0]
  let new = SensorsView.list[1]
  monitor.hoverRow(old, true, instant: true)
  let reading = monitor.readings.readout("cpu", latest: monitor.latest)
  let changes = Mutex(0)
  withObservationTracking {
    _ = monitor.readings.detail
  } onChange: {
    changes.withLock { $0 += 1 }
  }
  monitor.hoverRow(new, true)
  var sample = Snapshot()
  sample.thermal["cpu"] = 54
  monitor.ingest(sample)
  #expect(reading.value == 54)
  #expect(changes.withLock { $0 } == 0)
  monitor.hoverRow(old, true)
  #expect(changes.withLock { $0 } == 1)
  #expect(monitor.hover == old)
}

@Test @MainActor func pendingGraphCatchesUpOnCommitOrSideHandoff() {
  for handoff in [true, false] {
    let monitor = Monitor(isolated: true)
    monitor.current = .sensors
    let old = SensorsView.list[0]
    let new = SensorsView.list[1]
    monitor.hoverRow(old, true, instant: true)
    let changed = Mutex(false)
    withObservationTracking {
      _ = monitor.readings.detail
    } onChange: {
      changed.withLock { $0 = true }
    }
    monitor.hoverRow(new, true)
    monitor.ingest(Snapshot())
    #expect(!changed.withLock { $0 })
    if handoff {
      monitor.hoverRow(new, false)
      monitor.sideHover(old, inside: true)
    } else {
      monitor.hoverRow(new, true, instant: true)
    }
    #expect(monitor.hover == (handoff ? old : new))
    #expect(changed.withLock { $0 })
  }
}

@Test @MainActor func briefReversalAfterFastRowsKeepsOneNormalWait() async {
  var now = ContinuousClock.now
  var waits = [Duration]()
  let rows = RowFeedback(now: { now }) { waits.append($0) }
  rows.sensorPointerY = { 30 }
  rows.select(.charge, instant: true)
  for (index, gap) in [0, 16, 280, 125, 16, 400].enumerated() {
    now += .milliseconds(gap)
    let metric = SensorsView.list[index]
    rows.visit(metric, true)
    for _ in 0..<100 where rows.hover != metric { await Task.yield() }
    #expect(rows.hover == metric)
  }
  #expect(waits == [18, 32, 32, 18, 32, 18].map { Duration.milliseconds($0) })
}

@Test @MainActor func crossingDisplayedSensorStillCountsAsMotion() async {
  var now = ContinuousClock.now
  var waits = [Duration]()
  let rows = RowFeedback(now: { now }) { waits.append($0) }
  rows.sensorPointerY = { 30 }
  rows.select(.charge, instant: true)
  rows.visit(.maximumCapacity, true)
  now += .milliseconds(42)
  rows.visit(.charge, true)
  #expect(rows.hover == .charge)
  now += .milliseconds(42)
  rows.visit(.cycleCount, true)
  for _ in 0..<100 where rows.hover != .cycleCount { await Task.yield() }
  #expect(rows.hover == .cycleCount)
  #expect(waits == [.milliseconds(32)])
}

@Test @MainActor func sensorExitBetweenRowsDefersRedrawUntilHandoff() {
  let monitor = Monitor(isolated: true)
  monitor.current = .sensors
  let old = SensorsView.list[0]
  let next = SensorsView.list[1]
  monitor.hoverRow(old, true, instant: true)
  monitor.hoverRow(next, true)
  monitor.hoverRow(next, false)
  let changes = Mutex(0)
  withObservationTracking {
    _ = monitor.readings.detail
  } onChange: {
    changes.withLock { $0 += 1 }
  }
  monitor.ingest(Snapshot())
  #expect(changes.withLock { $0 } == 0)
  monitor.sideHover(old, inside: true)
  #expect(changes.withLock { $0 } == 1)
  #expect(monitor.hover == old)
}
