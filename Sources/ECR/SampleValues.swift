import Foundation

// The common metric names are stored once per process, not in each of ~3,000 samples.
// Slots are an in-memory detail. Disk history still uses the original keyed property list.
struct SampleValues: Codable, Sendable {
  static let thermal =
    Thermal.efficiency + Thermal.performance + Thermal.gpu + [
      "cpu", "hot", "gpu", "eff", "perf", "battery", "PSTR", "TH0x", "TW0P", "Ts0P", "Ts1P", "F0Ac",
      "F1Ac", "TaLP", "TaRF", "VP0R", "IPBR",
    ]
  private static let discrete = [Metric.maximumCapacity.id, Metric.cycleCount.id]
  private static let names: [String] =
    discrete + [
      "ram", Metric.charge.id,
      "pressure", "apps", "cached", "free", "used", "pageIn", "pageOut", "wired",
      "active", "compressed", "swap", "down", "up", "downen0", "upen0",
    ] + thermal.map { "t" + $0 }
  private static let index = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })

  private var samples = [Double](repeating: .nan, count: names.count)
  // Preserve previous module history, arbitrary interfaces and imported sensors.
  private var additional = Values()

  init(_ values: Values) {
    for (key, number) in values {
      if let slot = Self.index[key] {
        samples[slot] = number
      } else {
        additional[key] = number
      }
    }
  }

  // Resolve each series key once before traversing hundreds of points.
  struct Field: Sendable {
    fileprivate let key: String
    fileprivate let slot: Int?

    init(_ key: String) {
      self.key = key
      slot = SampleValues.index[key]
    }
  }

  subscript(key: String) -> Double? { self[Field(key)] }

  subscript(field: Field) -> Double? {
    guard let slot = field.slot else { return additional[field.key] }
    return samples[slot].isNaN ? nil : samples[slot]
  }

  func forEach(_ visit: (String, Double) -> Void) {
    for i in samples.indices where !samples[i].isNaN { visit(Self.names[i], samples[i]) }
    for (key, value) in additional { visit(key, value) }
  }

  mutating func aggregate(_ other: Self, count: Int, counts: inout [String: Int]?) {
    func update(_ key: String, _ old: Double?, _ value: Double?) -> Double? {
      guard let value else {
        if old != nil && counts?[key] == nil {
          if counts == nil { counts = [:] }
          counts?[key] = count - 1
        }
        return old
      }
      guard let old else {
        if counts == nil { counts = [:] }
        counts?[key] = 1
        return value
      }
      let divisor: Int
      if let seen = counts?[key] {
        divisor = min(count - 1, max(1, seen)) + 1
        counts?[key] = divisor
      } else {
        divisor = count
      }
      return old + (value - old) / Double(divisor)
    }
    for i in samples.indices {
      let value = other.samples[i]
      if value.isNaN && samples[i].isNaN { continue }
      // Cycle counters and macOS health are discrete readings. Keep the last observation.
      if i < Self.discrete.count {
        if !value.isNaN { samples[i] = value }
        continue
      }
      let previous = samples[i]
      samples[i] = update(Self.names[i], previous.isNaN ? nil : previous, value.isNaN ? nil : value) ?? .nan
    }
    for key in additional.keys where other.additional[key] == nil {
      _ = update(key, additional[key], nil)
    }
    for (key, value) in other.additional {
      additional[key] = update(key, additional[key], value)
    }
  }

  init(from decoder: Decoder) throws { self.init(try Values(from: decoder)) }

  func encode(to encoder: Encoder) throws {
    var values = Values(minimumCapacity: samples.count + additional.count)
    forEach { values[$0] = $1 }
    try values.encode(to: encoder)
  }
}
