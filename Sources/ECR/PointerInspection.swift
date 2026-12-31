#if DEBUG
  import AppKit
  import ScreenCaptureKit

  // Only isolated fixture windows. Store a brightness profile or title fingerprint,
  // never a frame, desktop contents or an application list.
  @MainActor private final class PanelFrames: NSObject, @preconcurrency SCStreamOutput {
    private var capture: SCStream?
    private let rows: Bool
    private(set) var painted = [UInt64]()
    private(set) var frames: [(time: UInt64, value: Int)] = []

    init(rows: Bool) { self.rows = rows }

    func start(_ window: NSWindow) async throws {
      let content = try await SCShareableContent.currentProcess
      guard let target = content.windows.first(where: { $0.windowID == window.windowNumber })
      else { throw FrameFailure.noWindow }
      let filter = SCContentFilter(desktopIndependentWindow: target)
      let config = SCStreamConfiguration()
      config.width = Int(window.frame.width)
      config.height = Int(window.frame.height)
      config.pixelFormat = kCVPixelFormatType_32BGRA
      config.ignoreShadowsSingleWindow = true
      config.showsCursor = false
      config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
      let stream = SCStream(filter: filter, configuration: config, delegate: nil)
      try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
      try await stream.startCapture()
      capture = stream
    }

    func stop() async {
      try? await capture?.stopCapture()
      capture = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
      guard let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
          as? [[SCStreamFrameInfo: Any]])?.first,
        let ticks = info[.displayTime] as? UInt64,
        info[.status] as? Int == SCFrameStatus.complete.rawValue,
        let image = buffer.imageBuffer, CVPixelBufferGetWidth(image) >= 190,
        CVPixelBufferGetHeight(image) >= 400, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
        CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return }
      defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
      guard let pixels = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) else { return }
      let stride = CVPixelBufferGetBytesPerRow(image)
      let height = CVPixelBufferGetHeight(image)
      let time = UInt64(CMClockMakeHostTimeFromSystemUnits(ticks).seconds * 1e9)
      if rows {
        // Require actual heading glyphs before counting an opening.
        if (6..<30).contains(where: { y in
          (12..<65).contains { x in pixels[y * stride + x * 4 + 2] > 180 }
        }) { painted.append(time) }
        // Sample the gap between the names and values, away from the cursor.
        let levels = (0..<21).map { i in Int(pixels[(69 + 15 * i) * stride + 166 * 4 + 2]) }
        let peak = levels.max()!
        frames.append((time, peak - levels.sorted()[10] >= 12 ? levels.firstIndex(of: peak)! : -1))
      } else {
        var hash = 1
        for y in (height - 33)..<(height - 12) {
          for x in 15..<180 {
            hash = hash &* 31 &+ (pixels[y * stride + x * 4 + 2] > 155 ? 1 : 0)
          }
        }
        frames.append((time, hash))
      }
    }
  }

  private enum FrameFailure: Error { case unavailable, noWindow, interrupted, selection, noFrames }

  extension Application.PanelDriver {
    // Explicit opt-in. Only moves over the fixture. No system clicks.
    func inspectFrames() async {
      let opening = CommandLine.arguments.contains("--opening-frames")
      let direct = CommandLine.arguments.contains("--direct-frames")
      guard testing, CommandLine.arguments.contains("--sweep"), opening || direct || CGPreflightPostEventAccess(),
        CGPreflightScreenCaptureAccess(), let original = CGEvent(source: nil)?.location,
        let top = NSScreen.screens.first?.frame.maxY else {
        print("frames unavailable")
        return
      }
      if !opening && !direct {
        guard NSEvent.pressedMouseButtons == 0,
          CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) >= 5
        else {
          print("frames pointer busy")
          return
        }
      }
      if direct {
        Sweep.active = true
        mainPanel.ignoresMouseEvents = true
        side.ignoresMouseEvents = true
      }
      defer {
        if direct {
          Sweep.active = false
          Sweep.pointer = nil
          mainPanel.ignoresMouseEvents = false
          side.ignoresMouseEvents = false
        }
      }
      var expected = original
      var moved = false
      func undisturbed() -> Bool {
        guard let pos = CGEvent(source: nil)?.location else { return false }
        return abs(pos.x - expected.x) <= 2 && abs(pos.y - expected.y) <= 2 && NSEvent.pressedMouseButtons == 0
      }
      defer {
        if moved && undisturbed() { CGWarpMouseCursorPosition(original) }
        close()
      }
      func move(_ point: CGPoint, in window: NSWindow) throws -> UInt64 {
        guard !direct, undisturbed(), window.isVisible, window.frame.contains(point),
          NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window.windowNumber
        else { throw FrameFailure.interrupted }
        let destination = CGPoint(x: point.x, y: top - point.y)
        guard let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
          mouseCursorPosition: destination, mouseButton: .left) else { throw FrameFailure.unavailable }
        moved = true
        expected = destination
        let start = DispatchTime.now().uptimeNanoseconds
        event.post(tap: .cghidEventTap)
        return start
      }
      func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
      var sample = Snapshot()
      sample.thermal = ["F0Md": 0, "F1Md": 0, "F0Ac": 2350, "F1Ac": 2420]
      for metric in SensorsView.list { sample.thermal[String(metric.id.dropFirst())] = 54 }
      sample.battery = Battery(charge: 85, maximum: 91, cycles: 250)
      model.ingest(sample)
      refresh()
      func click(_ module: Module) {
        guard let button = buttons[module]?.button, let window = button.window else { return }
        let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        clickIn(window, center)
      }
      func clickIn(_ window: NSWindow, _ center: CGPoint) {
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
          NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
        NSApp.sendEvent(mouse(.leftMouseDown))
      }
      func escape() {
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mainPanel.windowNumber,
          context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
          keyCode: 53) { NSApp.sendEvent(event) }
      }
      if opening {
        for module in [Module.sensors, .memory] {
          let monitor = PanelFrames(rows: true)
          click(module)
          await pause(300)
          do { try await monitor.start(mainPanel) }
          catch { print("frames failed", error); return }
          await pause(250)
          var times = [UInt64]()
          for i in 0...10 {
            close()
            if i == 0 { trimViews() }
            await pause(180)
            let start = DispatchTime.now().uptimeNanoseconds
            click(module)
            await pause(220)
            guard mainPanel.isVisible, model.current == module else { break }
            if let time = monitor.painted.first(where: { $0 >= start }) {
              if i == 0 { print("frames trimmed", module, Double(time - start) / 1e6) }
              else { times.append(time - start) }
            }
          }
          print("frames reopened", module, times.count, Sweep.stats(times))
          await monitor.stop()
          close()
        }
        return
      }
      for (index, screen) in NSScreen.screens.enumerated() where screen.visibleFrame.height > 660 {
        let rows = PanelFrames(rows: true)
        let chart = PanelFrames(rows: false)
        do {
          print("frames screen", index, screen.backingScaleFactor, screen.maximumFramesPerSecond)
          click(.sensors)
          model.period = .hour
          await pause(250)
          guard mainPanel.isVisible, model.current == .sensors else { throw FrameFailure.noWindow }
          let safe = screen.visibleFrame
          mainPanel.setFrameOrigin(CGPoint(x: index == 0 ? safe.minX + 4 : safe.maxX - mainPanel.frame.width - 4, y: safe.maxY - mainPanel.frame.height - 4))
          await pause(200)
          var previous: Metric?
          func enter(_ i: Int) throws -> UInt64 {
            let point = CGPoint(x: mainPanel.frame.midX, y: mainPanel.frame.maxY - CGFloat(69 + i * 15))
            guard direct else { return try move(point, in: mainPanel) }
            Sweep.pointer = point
            let metric = SensorsView.list[i]
            let start = DispatchTime.now().uptimeNanoseconds
            Sweep.enter(model, metric, leaving: previous)
            previous = metric
            return start
          }
          _ = try enter(0)
          await pause(300)
          guard model.hover == SensorsView.list[0], side.isVisible else {
            print("frames entry", model.hover?.id ?? "none")
            throw FrameFailure.selection
          }
          try await rows.start(mainPanel)
          try await chart.start(side)
          await pause(350)
          guard !rows.frames.isEmpty && !chart.frames.isEmpty else { throw FrameFailure.noFrames }
          var placements = [(String, UInt64)]()
          var commits = [(String, UInt64)]()
          let show = model.showSide
          model.rows.markerPlaced = { placements.append(($0, DispatchTime.now().uptimeNanoseconds)) }
          model.showSide = { metric in
            if let metric { commits.append((metric.id, DispatchTime.now().uptimeNanoseconds)) }
            show?(metric)
          }
          defer {
            model.rows.markerPlaced = nil
            model.showSide = show
          }
          var tick = ContinuousClock.now + .seconds(1)
          for dwell in [125, 16, 42] {
            placements.removeAll(keepingCapacity: true)
            commits.removeAll(keepingCapacity: true)
            var entries = [(UInt64, Int)]()
            let finalRow = dwell == 16 ? 5 : 3
            let path = Array(1...18) + Array((1...17).reversed()) + [finalRow]
            for i in path {
              entries.append((try enter(i), i))
              if ContinuousClock.now >= tick {
                sample.date = .now
                sample.thermal["cpu"] = sample.thermal["cpu"] == 54 ? 52 : 54
                model.ingest(sample)
                refresh()
                tick = .now + .seconds(1)
              }
              if dwell == 42 {
                await pause(17)
                let offset: CGFloat = entries.count <= 18 ? 6 : -6
                if direct {
                  Sweep.pointer?.y -= offset
                } else {
                  _ = try move(CGPoint(x: mainPanel.frame.midX,
                    y: mainPanel.frame.maxY - CGFloat(69 + i * 15) - offset), in: mainPanel)
                }
                await pause(25)
              } else { await pause(dwell) }
              if dwell == 125 && model.hover != SensorsView.list[i] { throw FrameFailure.selection }
            }
            await pause(250)
            guard model.hover == SensorsView.list[finalRow] else { throw FrameFailure.selection }
            var routing = [UInt64]()
            var presentation = [UInt64]()
            var chartPresentation = [UInt64]()
            var highlights = [UInt64]()
            var titles = [UInt64]()
            var late = 0
            for (i, entry) in entries.enumerated() {
              let (start, row) = entry
              let end = i + 1 < entries.count ? entries[i+1].0 : DispatchTime.now().uptimeNanoseconds
              let id = SensorsView.list[row].id
              let placed = placements.first { $0.0 == id && $0.1 >= start && $0.1 < end }?.1
              if let placed { routing.append(placed - start) }
              if let hit = rows.frames.first(where: { $0.time >= start && $0.time < end && $0.value == row }) {
                highlights.append(hit.time - start)
                if let placed, placed <= hit.time { presentation.append(hit.time - placed) }
              } else if rows.frames.contains(where: { $0.time >= end && $0.time - end < 40_000_000 && $0.value == row }) {
                late += 1
              }
              if let prior = chart.frames.last(where: { $0.time < start }),
                let last = chart.frames.last(where: { $0.time < end }), prior.value != last.value,
                let hit = chart.frames.first(where: { $0.time >= start && $0.time < end && $0.value == last.value }) {
                titles.append(hit.time - start)
                if let commit = commits.first(where: { $0.0 == id && $0.1 >= start && $0.1 <= hit.time }) {
                  chartPresentation.append(hit.time - commit.1)
                }
              }
            }
            print("frames phases", dwell, "routing", routing.count, Sweep.stats(routing),
              "marker-to-frame", presentation.count, Sweep.stats(presentation),
              "commits", commits.count, "commit-to-title", chartPresentation.count, Sweep.stats(chartPresentation))
            print("frames", dwell, "visits", entries.count, "highlights", highlights.count, Sweep.stats(highlights),
              "late", late, "changed titles", titles.count, Sweep.stats(titles), "final", model.hover?.id ?? "none")
          }
          if direct {
            // Remove an earlier row and verify the same metric shifts up one slot.
            model.options.hidden = [SensorsView.list[1].id]
            await pause(160)
            guard rows.frames.last?.value == 2,
              model.hover == SensorsView.list[3] else { throw FrameFailure.selection }
            model.options.hidden = []
            await pause(160)
            guard rows.frames.last?.value == 3 else { throw FrameFailure.selection }
            print("frames direct callbacks passed")
            await rows.stop()
            await chart.stop()
            close()
            await pause(150)
            continue
          }
          _ = try move(CGPoint(x: side.frame.midX, y: side.frame.midY), in: side)
          await pause(300)
          guard model.hover == SensorsView.list[3] else { throw FrameFailure.selection }
          clickIn(side, CGPoint(x: 115, y: side.frame.height - 26))
          await pause(250)
          guard model.hover == SensorsView.list[3] && side.isVisible else { throw FrameFailure.selection }
          _ = try enter(4)
          await pause(200)
          guard model.hover == SensorsView.list[4] && model.period == .day else { throw FrameFailure.selection }
          print("frames handoff passed")
          _ = try move(CGPoint(x: side.frame.midX, y: side.frame.midY), in: side)
          await pause(200)
          clickIn(side, CGPoint(x: side.frame.width - 75, y: side.frame.height - 26))
          await pause(250)
          guard !side.isVisible, model.options.hidden == [SensorsView.list[4].id] else {
            throw FrameFailure.selection
          }
          _ = try enter(4)
          await pause(200)
          guard model.hover == SensorsView.list[5] else { throw FrameFailure.selection }
          // Restore the isolated option and revisit the same position after a fresh entry.
          model.options.hidden = []
          _ = try enter(3)
          await pause(150)
          _ = try enter(4)
          await pause(200)
          guard model.hover == SensorsView.list[4] else { throw FrameFailure.selection }
          print("frames hide and restore passed")
          _ = try move(CGPoint(x: mainPanel.frame.midX, y: mainPanel.frame.maxY - 42), in: mainPanel)
          await pause(250)
          guard model.hover == .fans else { throw FrameFailure.selection }
          let origin = CGPoint(x: mainPanel.frame.midX, y: mainPanel.frame.maxY - 42)
          let target = CGPoint(x: side.frame.midX, y: side.frame.maxY - 175)
          for step in 1...20 {
            let fraction = CGFloat(step) / 20
            let p = CGPoint(x: origin.x + (target.x - origin.x) * fraction,
              y: origin.y + (target.y - origin.y) * fraction)
            _ = try move(p, in: mainPanel.frame.contains(p) ? mainPanel : side)
            await pause(14)
          }
          await pause(250)
          guard model.hover == .fans, model.fans.profile == .system else { throw FrameFailure.selection }
          _ = try enter(2)
          await pause(300)
          guard model.hover == SensorsView.list[2] else { throw FrameFailure.selection }
          escape()
          await pause(80)
          guard !side.isVisible, mainPanel.isVisible else { throw FrameFailure.selection }
          escape()
          await pause(80)
          guard !mainPanel.isVisible else { throw FrameFailure.selection }
          print("frames diagonal and escape passed")
        } catch {
          print("frames failed", error)
          await rows.stop()
          await chart.stop()
          return
        }
        await rows.stop()
        await chart.stop()
        close()
        await pause(150)
      }
      print("frames complete")
    }
  }
#endif
