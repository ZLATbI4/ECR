import Foundation

struct Battery: Sendable, Equatable {
  var present: Bool
  var charge: Double?
  var maximum: Double?
  var cycles: Double?

  init(charge: Double? = nil, maximum: Double? = nil, cycles: Double? = nil) {
    present = charge != nil || maximum != nil || cycles != nil
    self.charge = charge.flatMap { (0...100).contains($0) ? $0 : nil }
    self.maximum = maximum.flatMap { (1...100).contains($0) ? $0 : nil }
    self.cycles = cycles.flatMap { $0.isFinite && $0 >= 0 && $0.rounded() == $0 ? $0 : nil }
  }

  init(readings: Values, maximum: Double?) {
    let charge: Double?
    if let current = readings["CurrentCapacity"], let full = readings["MaxCapacity"],
      full.isFinite, full > 0, (0...full).contains(current)
    {
      charge = 100 * current / full
    } else {
      charge = nil
    }
    self.init(
      charge: charge, maximum: readings.isEmpty ? nil : maximum, cycles: readings["CycleCount"])
    present = !readings.isEmpty
  }

  // macOS reports battery health independently from the instantaneous full-charge estimate.
  static func maximumCapacity(in report: Data) -> Double? {
    guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
      let entries = root["SPPowerDataType"] as? [[String: Any]]
    else { return nil }
    for entry in entries {
      guard let health = entry["sppower_battery_health_info"] as? [String: Any] else { continue }
      let capacity = health["sppower_battery_health_maximum_capacity"]
      let value: Double?
      if let text = capacity as? String {
        value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines.union(["%"])))
      } else if let number = capacity as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
        value = number.doubleValue
      } else {
        continue
      }
      if let value, (1...100).contains(value) { return value }
    }
    return nil
  }

  private static let collector = Collector()

  static func readMaximumCapacity() async -> Double? {
    let args = ["-json", "-timeout", "10", "SPPowerDataType"]
    guard let data = await collector.read("/usr/sbin/system_profiler", args, timeout: .seconds(15))
    else { return nil }
    return maximumCapacity(in: data)
  }
}
