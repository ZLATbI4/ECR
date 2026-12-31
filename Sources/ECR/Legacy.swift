import Foundation
import SQLite3

enum Legacy {
  // Optional local migration. No names of networks, process data or license settings are read.
  static func load() -> History {
    load(from: URL.applicationSupportDirectory.appending(
      path: "iStat Menus/databases/iStatMenusStatus.db"), at: .now)
  }

  static func load(from file: URL, at reference: Date) -> History {
    var result = History()
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      return result
    }
    guard (Date.distantPast...Date.distantFuture).contains(reference) else { return result }
    let now = reference.timeIntervalSince1970
    // SQLite converts NULL and malformed text to zero when read as a double.
    func number(_ row: OpaquePointer, _ column: Int32) -> Double? {
      let type = sqlite3_column_type(row, column)
      guard type == SQLITE_FLOAT || type == SQLITE_INTEGER else { return nil }
      let value = sqlite3_column_double(row, column)
      return value.isFinite ? value : nil
    }
    func read(_ prefix: String, _ span: Double, _ bucket: Int) -> [Point] {
      let cutoff = Int(now - span)
      var points = [Int: Values]()
      func query(_ sql: String, _ consume: (OpaquePointer, inout Values) -> Void) {
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return }
        while sqlite3_step(st) == SQLITE_ROW {
          guard let timestamp = number(st, 0), timestamp >= Double(cutoff), timestamp <= now else { continue }
          let time = Int(timestamp)
          consume(st, &points[time / bucket * bucket, default: [:]])
        }
      }
      query(
        "SELECT time,uuid,value,type FROM \(prefix)_sensorhistory WHERE time >= \(cutoff) ORDER BY time"
      ) { row, v in
        guard let name = sqlite3_column_text(row, 1) else { return }
        let key = String(cString: name)
        guard let value = number(row, 2) else { return }
        if sqlite3_column_int(row, 3) == 0 && value < 10 { return }
        switch key {
        case "CUS_AS_CORE_AVERAGE": v["tcpu"] = value
        case "CUS_BATTERY_AVERAGE": v["tbattery"] = value
        case _ where key.count == 4: v["t" + key] = value
        case _ where sqlite3_column_int(row, 3) == 1: v["tTH0x"] = value
        default: break
        }
      }
      query(
        "SELECT time,wired,active,inactive,free,swapused,total,compressed,pagesinsf,pageoutsf FROM \(prefix)_memoryhistory WHERE empty=0 AND time >= \(cutoff) ORDER BY time"
      ) { row, v in
        func bytes(_ n: Int32) -> Double? { number(row, n).map { $0 * 1024 } }
        let wired = bytes(1), active = bytes(2), compressed = bytes(7)
        if let wired { v["wired"] = wired }
        if let active { v["active"] = active }
        if let compressed { v["compressed"] = compressed }
        if let wired, let compressed {
          if let active { v["used"] = wired + active + compressed }
          if let total = bytes(6), total > 0 { v["pressure"] = (wired + compressed) * 100 / total }
        }
        if let inactive = bytes(3), let free = bytes(4) { v["free"] = inactive + free }
        if let swap = number(row, 5) { v["swap"] = swap }
        if let input = number(row, 8) { v["pageIn"] = input }
        if let output = number(row, 9) { v["pageOut"] = output }
      }
      query(
        "SELECT time,sum(download),sum(upload) FROM \(prefix)_networkhistory WHERE time >= \(cutoff) GROUP BY time ORDER BY time"
      ) { row, v in
        if let down = number(row, 1) { v["down"] = down }
        if let up = number(row, 2) { v["up"] = up }
      }
      return points.keys.sorted().compactMap { time in
        guard let values = points[time]?.filter({ $0.value.isFinite }), !values.isEmpty else { return nil }
        return Point(time: Date(timeIntervalSince1970: Double(time)), values: values)
      }
    }
    result.recent = read("hour", 3600, 6)
    result.minutes = read("day", 86400, 60)
    let week = read("week", 604800, 3600)
    result.hours =
      read("month", 2_592_000, 3600).filter { $0.time < (week.first?.time ?? .distantFuture) }
      + week
    return result
  }
}
