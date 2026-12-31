import Foundation
import Synchronization

// Each collector owns one serial lane. Pipe waits never occupy the main actor
// or a cooperative executor, and a replacement waits for the previous child.
struct Collector: Sendable {
  private let queue = DispatchQueue(label: "ECR.collector", qos: .utility)

  func read(_ path: String, _ arguments: [String], timeout: Duration, limit: Int = 4 << 20) async -> Data? {
    let cancelled = Mutex(false)
    let deadline = ContinuousClock.now + timeout
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        queue.async {
          func running() -> Bool {
            ContinuousClock.now < deadline && !cancelled.withLock { $0 }
          }
          func collect() -> Data? {
            guard running() else { return nil }
            let child = Process()
            child.executableURL = URL(filePath: path)
            child.arguments = arguments
            let pipe = Pipe()
            child.standardOutput = pipe
            child.standardError = FileHandle.nullDevice
            child.standardInput = FileHandle.nullDevice
            let reader = pipe.fileHandleForReading
            let fd = reader.fileDescriptor
            defer { try? reader.close() }
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
            do { try child.run() } catch { return nil }
            defer {
              if child.isRunning {
                child.terminate()
                let grace = ContinuousClock.now + .milliseconds(150)
                while child.isRunning && ContinuousClock.now < grace { usleep(10_000) }
                if child.isRunning { kill(child.processIdentifier, SIGKILL) }
              }
              child.waitUntilExit()
            }
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 16384)
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            while running() {
              let ready = poll(&event, 1, 25)
              if ready == 0 || (ready < 0 && errno == EINTR) { continue }
              guard ready > 0 else { return nil }
              let n = Darwin.read(fd, &buffer, buffer.count)
              if n < 0 && (errno == EAGAIN || errno == EINTR) { continue }
              guard n >= 0, bytes.count + n <= limit else { return nil }
              if n == 0 {
                while child.isRunning && running() { usleep(10_000) }
                guard running(), !child.isRunning, child.terminationStatus == 0 else { return nil }
                return bytes
              }
              bytes.append(buffer, count: n)
            }
            return nil
          }
          continuation.resume(returning: collect())
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
    }
  }
}
