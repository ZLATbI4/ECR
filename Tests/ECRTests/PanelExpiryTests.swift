import Testing
@testable import ECR

@Test func hiddenHostsExpireIndependently() {
  let start = ContinuousClock.now
  var expiry = PanelExpiry()
  #expect(expiry.update(hidden: [.memory], at: start) == start + .seconds(45))
  #expect(expiry.update(hidden: [.memory, .network], at: start + .seconds(20)) == start + .seconds(45))
  #expect(expiry.update(hidden: [.memory, .sensors], at: start + .seconds(40)) == start + .seconds(45))
  #expect(expiry.expired(at: start + .seconds(45)) == [.memory])
  #expect(expiry.update(hidden: [.sensors], at: start + .seconds(45)) == start + .seconds(85))
  #expect(expiry.update(hidden: [], at: start + .seconds(46)) == nil)
  #expect(expiry.expired(at: start + .seconds(90)).isEmpty)
}
