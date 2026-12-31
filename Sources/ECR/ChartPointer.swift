import Foundation
import Observation

// Keep the exact position even if the nearest sample stays the same.
// The view reprojects this position when its data or geometry changes.
@MainActor @Observable final class ChartPointer {
  typealias Sample = (Date, Double)
  @ObservationIgnored private var position: CGFloat?
  private var revision = 0

  func selected(in points: [Sample], x: (Date) -> CGFloat) -> Sample? {
    _ = revision
    return nearest(position, in: points, x: x)
  }

  @discardableResult
  func move(to next: CGFloat?, in points: [Sample], x: (Date) -> CGFloat) -> Bool {
    guard next != position else { return false }
    let previous = position
    position = next
    guard nearest(previous, in: points, x: x)?.0 != nearest(next, in: points, x: x)?.0 else {
      return false
    }
    revision &+= 1
    return true
  }

  private func nearest(_ cursor: CGFloat?, in points: [Sample], x: (Date) -> CGFloat) -> Sample? {
    guard let cursor, !points.isEmpty else { return nil }
    var lo = 0
    var hi = points.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if x(points[mid].0) < cursor { lo = mid + 1 } else { hi = mid }
    }
    if lo == 0 { return points[0] }
    if lo == points.count { return points[lo - 1] }
    return cursor - x(points[lo - 1].0) <= x(points[lo].0) - cursor ? points[lo - 1] : points[lo]
  }
}
