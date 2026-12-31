// Display metadata only. Collection and privileged controls have independent allowlists.
struct SensorDisplay: Identifiable {
  let key: String
  let metric: Metric
  let low: Double
  let high: Double
  var id: String { metric.id }

  init(_ key: String, _ title: String, _ unit: Unit = .degrees, low: Double = 0, high: Double = 105) {
    self.key = key
    metric = Metric("t" + key, title, unit)
    self.low = low
    self.high = high
  }

  private static func cores(_ keys: [String], _ name: String) -> [Self] {
    keys.enumerated().map { Self($0.element, name + " " + String($0.offset + 1)) }
  }

  static let temperatures = [
    Self("TW0P", "AirPort"), Self("TaLP", "Airflow 1"), Self("TaRF", "Airflow 2"),
    Self("cpu", "CPU Core Average"),
  ] + cores(Thermal.efficiency, "CPU Efficiency Core")
    + cores(Thermal.performance, "CPU Performance Core") + cores(Thermal.gpu, "GPU") + [
      Self("Ts0P", "Palm Rest 1", low: 15, high: 45), Self("Ts1P", "Palm Rest 2", low: 15, high: 45),
    ]

  static let ssd = Self("TH0x", "SSD", high: 75)
  static let battery = Self("battery", "Battery Temperature", high: 45)
  static let power = Self("PSTR", "Total Power", .watts, high: 90)
  static let voltage = Self("VP0R", "Power Bus Rail", .volts, high: 18)
  static let current = Self("IPBR", "Battery Power Bus", .amps, high: 8)

  static func fan(_ index: Int, in s: Snapshot) -> Self {
    let prefix = "F\(index)"
    return Self(prefix + "Ac", s.fanName(index), .rpm,
      low: s.thermal[prefix + "Mn"] ?? 0, high: s.thermal[prefix + "Mx"] ?? 6800)
  }
}
