import Foundation

struct Pair: Codable, Equatable, Sendable {
  var incoming = 0.0
  var outgoing = 0.0

  static func + (a: Pair, b: Pair) -> Pair {
    Pair(incoming: a.incoming + b.incoming, outgoing: a.outgoing + b.outgoing)
  }

  func since(_ prior: Pair?) -> Pair {
    guard let prior else { return Pair() }
    return Pair(
      incoming: max(0, incoming - prior.incoming), outgoing: max(0, outgoing - prior.outgoing))
  }

  func rate(_ duration: Double) -> Pair {
    guard duration > 0 else { return Pair() }
    return Pair(incoming: incoming / duration, outgoing: outgoing / duration)
  }
}

typealias Values = [String: Double]

struct Thermal {
  // Mac14,5 (M2 Max). Other SMC keys remain individually accessible by name.
  static let efficiency = ["Tp1h", "Tp1l", "Tp1p", "Tp1t"]
  static let performance = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]
  static let gpu = ["Tg0f", "Tg0j", "Tg1h"]
  static let battery = ["TB1T", "TB2T"]
  static func readings(_ raw: Values) -> Values {
    var result = raw
    func valid(_ keys: [String]) -> [Double] {
      keys.compactMap { raw[$0] }.filter { (10...130).contains($0) }
    }
    func mean(_ values: [Double]) -> Double? {
      values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
    let cores = valid(efficiency + performance)
    result["cpu"] = mean(cores)
    result["hot"] = cores.max()
    result["eff"] = mean(valid(efficiency))
    result["perf"] = mean(valid(performance))
    result["gpu"] = mean(valid(gpu))
    result["battery"] = mean(valid(battery))
    return result
  }
}

struct Memory {
  var raw: Values = [:]
  var total = Double(ProcessInfo.processInfo.physicalMemory)
  var apps: Double { max(0, raw["anonymous", default: 0] - raw["purgeable", default: 0]) }
  var wired: Double { raw["wired", default: 0] }
  var compressed: Double { raw["compressed", default: 0] }
  var used: Double { min(total, (raw["active"] ?? 0) + wired + compressed) }
  var free: Double { (raw["free"] ?? 0) + (raw["inactive"] ?? 0) }
  var pressurePercent: Double { (wired + compressed) * 100 / max(1, total) }
  var cached: Double { raw["files", default: 0] + raw["purgeable", default: 0] }
  var percent: Double { total > 0 ? 100 * used / total : 0 }
  var pressure: String {
    switch raw["pressure"] {
    case 1: "Normal"
    case 2: "Warning"
    case 4: "Critical"
    default: "Unavailable"
    }
  }
}

struct TaskUsage: Identifiable {
  var id: String
  var name: String { id.split(separator: ".").dropLast().joined(separator: ".") }
  var memory = 0.0
  var io = Pair()
}

extension TaskUsage {
  func insertLeader(into rows: inout [TaskUsage]) {
    func score(_ row: TaskUsage) -> Double {
      row.io.incoming + row.io.outgoing
    }
    let value = score(self)
    if rows.count == 5 {
      guard let last = rows.last, value > score(last) else { return }
      rows.removeLast()
    }
    let index = rows.firstIndex { score($0) < value } ?? rows.endIndex
    rows.insert(self, at: index)
  }
}

struct Snapshot {
  var date = Date.now
  var memory = Memory()
  var thermal: Values = [:]
  var battery = Battery()
  var fanCount: Int {
    if let count = thermal["FNum"] ?? thermal["inferredFans"] { return count == 0 ? 0 : count == 1 ? 1 : 2 }
    for i in [1, 0] where thermal["F\(i)Ac"] != nil || thermal["F\(i)Md"] != nil {
      return i + 1
    }
    return 0
  }

  func fanName(_ index: Int) -> String {
    fanCount == 1 ? "Fan" : index == 0 ? "Left Fan" : "Right Fan"
  }

  var singleFanRange: ClosedRange<Double>? {
    guard thermal["FNum"] == 1, let speed = thermal["F0Ac"], thermal["F1Ac"] == nil, thermal["F0Md"] != nil,
      let low = thermal["F0Mn"], let high = thermal["F0Mx"],
      low >= 0, high <= 15000, low.rounded(.up) < high.rounded(.down),
      let target = thermal["F0Tg"], (low...high).contains(target) || (target == 0 && (0...(high * 1.05)).contains(speed))
    else { return nil }
    return low.rounded(.up)...high.rounded(.down)
  }
  var interfaces: [String: Pair] = [:]
  var addresses: [String: String] = [:]
  var steps: [String: Pair] = [:]
  var rates: [String: Pair] = [:]
  var pages = Pair()
  var services = [String: String]()

  static func sum(_ data: [String: Pair], _ selection: String) -> Pair {
    if !selection.isEmpty { return data[selection] ?? Pair() }
    return data.reduce(into: Pair()) { sum, item in
      if item.key.hasPrefix("en") { sum = sum + item.value }
    }
  }
}
