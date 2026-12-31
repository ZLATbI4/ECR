import Foundation
import MacStats
import SystemConfiguration

actor Sampler {
  private var lastTime: Double?
  private var lastInterfaces = [String: Pair]()
  private var lastPages: Pair?
  private var services = [String: String]()
  private var detectedFans = 0
  private var hasBattery = false
  private var maximumCapacity: Double?
  private var nextCapacityCheck = ContinuousClock.Instant.now
  private var nextServiceCheck = ContinuousClock.Instant.now
  private var capacityTask: Task<Void, Never>?
  private let capacityRead: @Sendable () async -> Double?

  init(capacityRead: @escaping @Sendable () async -> Double? = Battery.readMaximumCapacity) {
    self.capacityRead = capacityRead
  }

  func refreshCapacityIfNeeded() {
    guard capacityTask == nil, ContinuousClock.now >= nextCapacityCheck else { return }
    capacityTask = Task { [weak self, capacityRead] in
      guard !Task.isCancelled else { return }
      let result = await capacityRead()
      await self?.finishCapacityRead(result)
    }
  }

  private func finishCapacityRead(_ result: Double?) {
    guard !Task.isCancelled else { return }
    if let result { maximumCapacity = result }
    nextCapacityCheck = .now + .seconds(result == nil ? 900 : 6 * 3600)
    capacityTask = nil
  }

  func pause() async {
    let task = capacityTask
    task?.cancel()
    await task?.value
    capacityTask = nil
    lastTime = nil
    lastPages = nil
    nextServiceCheck = .now
  }

  // Share the connection and serialization with normal sampling.
  func fanModes(single: Bool) -> Values {
    readFanModes(single).mapValues(\.doubleValue)
  }

  func sample() -> Snapshot {
    var s = Snapshot()
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - (lastTime ?? now)
    let continuous = (0.05...30).contains(elapsed)
    lastTime = now
    let net = networkStats()
    s.addresses = localAddresses()
    for (key, row) in net {
      let current = Pair(incoming: row[0].doubleValue, outgoing: row[1].doubleValue)
      s.interfaces[key] = current
      let step = current.since(lastInterfaces[key])
      s.steps[key] = step
      s.rates[key] = continuous ? step.rate(elapsed) : Pair()
    }
    lastInterfaces = s.interfaces
    s.memory = Memory(raw: memoryStats().mapValues(\.doubleValue))
    if let ins = s.memory.raw["ins"], let outs = s.memory.raw["outs"] {
      let pages = Pair(incoming: ins, outgoing: outs)
      s.pages = continuous ? pages.since(lastPages).rate(elapsed / Double(getpagesize())) : Pair()
      lastPages = pages
    } else {
      lastPages = nil
    }
    s.thermal = Thermal.readings(sensors().mapValues(\.doubleValue))
    // Built-in hardware is fixed. A missed poll must not remove controls during reset.
    detectedFans = max(detectedFans, s.fanCount)
    if s.thermal["FNum"] == nil && detectedFans > 0 {
      s.thermal["inferredFans"] = Double(detectedFans)
    }
    let battery = batteryStats().mapValues(\.doubleValue)
    if !battery.isEmpty { refreshCapacityIfNeeded() }
    s.battery = Battery(readings: battery, maximum: maximumCapacity)
    hasBattery = hasBattery || s.battery.present
    s.battery.present = hasBattery
    if !hasBattery {
      s.thermal["battery"] = nil
      s.thermal["IPBR"] = nil
    }
    if ContinuousClock.now >= nextServiceCheck {
      if let prefs = SCPreferencesCreate(nil, "ECR" as CFString, nil),
        let all = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService]
      {
        services = [:]
        for service in all {
          guard let name = SCNetworkServiceGetName(service) as String?,
            let hardware = SCNetworkServiceGetInterface(service)
          else { continue }
          let key = SCNetworkInterfaceGetBSDName(hardware) as String? ?? name
          services[key] = name
        }
      }
      nextServiceCheck = .now + .seconds(30)
    }
    s.services = services
    return s
  }
}

// Process enumeration can take several milliseconds and does not use SMC.
actor MemoryRanking {
  func memoryLeaders() -> [TaskUsage] {
    guard !Task.isCancelled else { return [] }
    var rows: [TaskUsage] = []
    rows.reserveCapacity(5)
    enumerateMemoryLeaders { name, pid, bytes in
      let id = String(cString: name) + "." + String(pid)
      rows.append(TaskUsage(id: id, memory: Double(bytes)))
    }
    return rows
  }
}

// A failed command breaks the rate baseline. Keep the displayed ranking until
// two successful snapshots from this panel visit are available.
struct NetworkWindow {
  private var previous: (counters: [String: Pair], time: Double)?

  mutating func advance(_ counters: [String: Pair], at time: Double)
    -> (counters: [String: Pair], elapsed: Double)?
  {
    guard !counters.isEmpty, time.isFinite else {
      previous = nil
      return nil
    }
    defer { previous = (counters, time) }
    guard let previous, time > previous.time else { return nil }
    return (previous.counters, time - previous.time)
  }
}

actor NetworkTasks {
  static func parse(_ output: String) -> [String: Pair] {
    var result = [String: Pair]()
    for line in output.split(separator: "\n") {
      let items = line.split(separator: ",", omittingEmptySubsequences: false)
      guard items.count >= 3, let a = Double(items[1]), let b = Double(items[2]), a.isFinite, b.isFinite, a >= 0, b >= 0, !items[0].isEmpty
      else { continue }
      result[String(items[0])] = Pair(incoming: a, outgoing: b)
    }
    return result
  }
  func leaders(in next: [String: Pair], since last: [String: Pair], elapsed: Double) -> [TaskUsage]
  {
    var rows = [TaskUsage]()
    for (id, value) in next {
      let task = TaskUsage(id: id, io: value.since(last[id]).rate(elapsed))
      task.insertLeader(into: &rows)
    }
    return rows
  }

  private let collector = Collector()

  func read() async -> [String: Pair] {
    let args = ["-P", "-L", "1", "-x", "-n", "-J", "bytes_in,bytes_out"]
    guard let output = await collector.read("/usr/bin/nettop", args, timeout: .seconds(4)),
      !Task.isCancelled else { return [:] }
    return Self.parse(String(decoding: output, as: UTF8.self))
  }
}
