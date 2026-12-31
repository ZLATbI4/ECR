enum TemperatureUnit: String, Codable {
  case celsius, fahrenheit

  private var symbol: String { self == .celsius ? "°C" : "°F" }
  private var scale: Double { self == .celsius ? 1 : 1.8 }

  // Samples, history and fan rules always use Celsius.
  func format(_ celsius: Double, precise: Bool = false) -> String {
    let value = celsius * scale + (self == .celsius ? 0 : 32)
    return Format.number(value, precise ? 1 : 0) + symbol
  }

  func formatDifference(_ celsius: Double) -> String {
    Format.number(celsius * scale) + symbol
  }
}
