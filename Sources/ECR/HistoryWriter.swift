import Foundation

/// One writer per monitoring session. A slow disk retains at most the active
/// snapshot and the newest pending generation. A failed write can be retried.
@MainActor final class HistoryWriter {
  private struct Request {
    let snapshot: History
    let failed: @MainActor () -> Void
  }

  private let save: @Sendable (History) throws -> Void
  private var pending: Request?
  private var active: UInt64?
  private var saved: UInt64?
  var idle: Bool { active == nil }

  init(save: @escaping @Sendable (History) throws -> Void = { try $0.save() }) {
    self.save = save
  }

  func submit(_ copy: History, failed: @escaping @MainActor () -> Void) {
    if let last = pending?.snapshot.revision ?? active ?? saved, last >= copy.revision { return }
    let request = Request(snapshot: copy, failed: failed)
    if idle { start(request) } else { pending = request }
  }

  private func start(_ request: Request) {
    let copy = request.snapshot
    active = copy.revision
    Task { [save] in
      do {
        try await Task.detached(priority: .utility) { try save(copy) }.value
        saved = copy.revision
      } catch { request.failed() }
      active = nil
      if let next = pending {
        pending = nil
        start(next)
      }
    }
  }

  // Keep the UI responsive even if a filesystem operation stops making progress.
  func flush(_ latest: History, until deadline: ContinuousClock.Instant = .now + .seconds(5)) async -> Bool {
    submit(latest) {}
    while !idle {
      guard ContinuousClock.now < deadline else { return false }
      do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
    }
    return saved == latest.revision
  }
}
