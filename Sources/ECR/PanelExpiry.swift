// Switching between two panels must not extend the third panel's lifetime.
struct PanelExpiry {
  typealias Instant = ContinuousClock.Instant
  private var deadlines: [Module: Instant] = [:]

  mutating func update(hidden: Set<Module>, at now: Instant) -> Instant? {
    deadlines = deadlines.filter { hidden.contains($0.key) }
    for module in hidden where deadlines[module] == nil {
      deadlines[module] = now + .seconds(45)
    }
    return deadlines.values.min()
  }

  func expired(at now: Instant) -> Set<Module> {
    Set(deadlines.compactMap { $0.value <= now ? $0.key : nil })
  }
}
