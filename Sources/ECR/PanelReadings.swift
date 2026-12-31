import Observation

@MainActor @Observable final class SensorReadout {
  private(set) var value: Double?
  private(set) var stale = false

  func update(current: Double?, last: Double?) {
    value = current ?? last
    stale = current == nil
  }
}

// Scalar readings have independent subscriptions. The surrounding list only
// needs the battery fields, number of fans, their ranges and current modes.
private struct SensorLayout: Equatable {
  let battery: Battery
  let fans: Int
  let fanFields: [Double?]

  init(_ sample: Snapshot) {
    battery = sample.battery
    fans = sample.fanCount
    fanFields = ["F0Mn", "F0Mx", "F1Mn", "F1Mx", "F0Md", "F1Md"].map { sample.thermal[$0] }
  }
}

// All consumers share one sample. A hidden view catches up on activation.
@MainActor @Observable final class PanelReadings {
  @ObservationIgnored private var reading = Snapshot()
  @ObservationIgnored private var sensorRevision = 0
  @ObservationIgnored private var readouts: [String: SensorReadout] = [:]
  private var layout: SensorLayout?
  private var revision = 0
  private var networkRevision = 0
  private var memoryRevision = 0
  private var detailRevision = 0
  private var choicesRevision = 0

  var sample: Snapshot {
    get { _ = revision; return reading }
    set {
      let changed = reading.fanCount != newValue.fanCount ||
        reading.battery.present != newValue.battery.present ||
        reading.interfaces.keys != newValue.interfaces.keys
      reading = newValue
      revision &+= 1
      if changed { choicesRevision = revision }
    }
  }

  var choices: Snapshot { _ = choicesRevision; return reading }
  var detail: Snapshot { _ = detailRevision; return reading }

  func refreshDetail() { detailRevision = revision }

  func invalidateHistory() { revision &+= 1 }

  func resetSession() {
    revision &+= 1
    networkRevision = revision
  }

  func snapshot(_ module: Module) -> Snapshot {
    switch module {
    case .network: _ = networkRevision
    case .memory: _ = memoryRevision
    case .sensors: _ = layout
    }
    return reading
  }

  // Only the fixed thermal catalog uses this path. Network IDs never enter it.
  func readout(_ key: String, latest: Values) -> SensorReadout {
    if let item = readouts[key] { return item }
    let item = SensorReadout()
    item.update(current: reading.thermal[key], last: latest[key])
    readouts[key] = item
    return item
  }

  func refresh(_ module: Module, latest: Values) {
    switch module {
    case .network: networkRevision = revision
    case .memory: memoryRevision = revision
    case .sensors:
      guard sensorRevision != revision else { return }
      for (key, item) in readouts {
        item.update(current: reading.thermal[key], last: latest[key])
      }
      layout = SensorLayout(reading)
      sensorRevision = revision
    }
  }
}
