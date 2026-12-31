import Foundation
import MacStats

@MainActor @Observable final class CacheAction {
  var running = false
  var message = ""
  @ObservationIgnored private var dismissal: Task<Void, Never>?

  @discardableResult
  func showResult(_ text: String) -> Task<Void, Never> {
    dismissal?.cancel()
    message = text
    let task = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(3500)) } catch { return }
      guard !Task.isCancelled else { return }
      self?.message = ""
    }
    dismissal = task
    return task
  }

  func purge() {
    guard !running else { return }
    dismissal?.cancel()
    running = true
    message = "Waiting for macOS…"
    let before = Self.cached()
    Task {
      defer { running = false }
      if let error = await Self.authorize() {
        showResult(error)
      } else {
        try? await Task.sleep(for: .milliseconds(500))
        showResult("Cache   " + Format.gb(before) + " → " + Format.gb(Self.cached()))
      }
    }
  }

  private static func cached() -> Double {
    Memory(raw: memoryStats().mapValues(\.doubleValue)).cached
  }

  @concurrent private static func authorize() async -> String? {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/osascript")
    process.arguments = ["-e", #"do shell script "/usr/sbin/purge" with administrator privileges"#]
    let errors = Pipe()
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    do {
      try process.run()
      let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      process.waitUntilExit()
      if process.terminationStatus == 0 { return nil }
      return text.contains("(-128)") ? "Cancelled" : "Cannot purge cache. Check authorization."
    } catch { return error.localizedDescription }
  }
}
