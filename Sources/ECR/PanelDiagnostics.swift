#if DEBUG
  import SwiftUI

  extension Application.PanelDriver {
    func run() async {
      precondition(testing)
      try? await Task.sleep(for: .seconds(2))
      setbuf(stdout, nil)
      if CommandLine.arguments.contains("--fan-pointer") {
        await inspectFanPointer()
        return
      }
      if CommandLine.arguments.contains("--benchmark") {
        await runBenchmark()
        return
      }
      if CommandLine.arguments.contains("--memory") {
        await inspectMemory()
        return
      }
      let modules: [Module] = [.network, .memory, .sensors]
      for round in 1...3 {
        for module in modules {
          guard let button = buttons[module]?.button else { fatalError("Missing button") }
          let start = ContinuousClock.now
          guard let action = button.action, button.sendAction(action, to: button.target) else {
            fatalError("Action failed")
          }
          mainPanel.displayIfNeeded()
          let latency = start.duration(to: .now)
          print(
            "action", round, module, "time", latency, "frame", mainPanel.frame, "button",
            button.window?.frame ?? .zero)
          guard mainPanel.isVisible && model.current == module && !model.settings else {
            print("failure open", round, module, model.current?.rawValue ?? "none", mainPanel.isVisible, mainPanel.screen != nil)
            preconditionFailure()
          }
          try? await Task.sleep(for: .milliseconds(180))
          if module == .memory { print("memory processes", model.memoryProcesses.count) }
          if round == 1 {
            model.setHover(
              module == .sensors ? .fans : Metric("pressure", "Pressure", .percent),
              instant: true)
            precondition(side.isVisible)
          }
          if round == 2 {
            print("before toggle", mainPanel.isVisible, model.current as Any)
            precondition(mainPanel.isVisible && button.sendAction(action, to: button.target))
            try? await Task.sleep(for: .milliseconds(60))
            print("after toggle", mainPanel.isVisible, model.current as Any)
            precondition(!mainPanel.isVisible)
          }
        }
      }
      close()
      await inspectButtonEvents()
      await inspectNavigation()
      inspectTemperatureGap()
      print("closed", !mainPanel.isVisible && !side.isVisible)
      precondition(testing)
      model.snapshot.thermal["F0Md"] = 0
      model.snapshot.thermal["F1Md"] = 0
      model.fans.select(.high)
    }

    // Reuse the native action path without flashing windows or activating controls.
    private func inspectMemory() async {
      // Let startup service registration settle before comparing AppIntents stacks.
      try? await Task.sleep(for: .seconds(4))
      print("memory baseline")
      try? await Task.sleep(for: .seconds(3))
      mainPanel.alphaValue = 0
      side.alphaValue = 0
      mainPanel.ignoresMouseEvents = true
      side.ignoresMouseEvents = true
      let modules: [Module] = [.network, .memory, .sensors]
      // Transparent windows still receive SwiftUI tracking callbacks under a stationary pointer.
      Sweep.suppressPointer = true
      defer { Sweep.suppressPointer = false }
      let endurance = CommandLine.arguments.contains("--endurance")
      if endurance { holdForExpiry(true) }
      let collector = Collector()
      var started = 0
      var ended = 0
      model.isolatedCounters = {
        started += 1
        defer { ended += 1 }
        _ = await collector.read("/bin/sleep", ["5"], timeout: .seconds(4))
        return [:]
      }
      defer { model.isolatedCounters = nil }
      let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
      let cycles = endurance && CommandLine.arguments.contains("--cycles")
      let longRun = CommandLine.arguments.contains("--long-run")
      let enduranceRounds = longRun ? 800 : 200
      let rounds = cycles ? (longRun ? 200 : 60) : (endurance ? enduranceRounds : 40)
      func releasedProbe(_ view: AnyObject?) -> () -> Bool {
        precondition(view != nil)
        return { [weak view] in view == nil }
      }
      let chartsOnly = CommandLine.arguments.contains("--charts-only")
      for round in 1...rounds {
        for module in modules {
          guard let button = buttons[module]?.button, let action = button.action else {
            fatalError("Missing status item")
          }
          let opened = ContinuousClock.now
          precondition(button.sendAction(action, to: button.target))
          mainPanel.displayIfNeeded()
          if cycles && round % 10 == 1 { print("rebuilt", module, opened.duration(to: .now)) }
          precondition(model.current == module && mainPanel.isVisible)
          let metric =
            module == .sensors
            ? [chartsOnly ? Metric.batteryTemperature : Metric.fans, .charge, .maximumCapacity, .cycleCount][round % 4]
            : module == .memory
              ? Metric("used", "Memory", .percent) : Metric("down", "Download", .speed)
          model.setHover(metric, instant: true)
          side.displayIfNeeded()
          precondition(side.isVisible)
          try? await Task.sleep(for: .milliseconds(45))
          close()
          precondition(
            mainPanel.contentView?.subviews.isEmpty == true && hosts.values.allSatisfy { $0.window == nil }
              && side.contentView == nil && !hasOutsideMonitor
              && processTask == nil)
          try? await Task.sleep(for: .milliseconds(35))
        }
        if round.isMultiple(of: 10) {
          try? await Task.sleep(for: .milliseconds(700))
          print("checkpoint", round * 3, "hosts", hosts.count, "registrations", outsideRegistrations)
          if endurance {
            footprint("batch")
            if cycles {
              let probes = hosts.values.map { releasedProbe($0) }
              trimViews()
              try? await Task.sleep(for: .seconds(1))
              precondition(probes.count == 3 && probes.allSatisfy { $0() })
              precondition(hosts.isEmpty && !hasOutsideMonitor && side.contentView == nil)
              footprint("released")
              try? await Task.sleep(for: .milliseconds(500))
              footprint("idle cycle")
            }
            if [40, 120, 200, 400, 600, 800].contains(round) && CommandLine.arguments.contains("--inspect-heap") {
              try? await Task.sleep(for: .seconds(4))
            }
            print("batch CPU ms", Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu) / 1e6)
          }
        }
      }
      print("outside registrations", outsideRegistrations)
      precondition(started == 0)
      if cycles { holdForExpiry(false); return }
      if endurance {
        open(.sensors, settings: true)
        mainPanel.displayIfNeeded()
        let settingsReleased = releasedProbe(mainPanel.contentView?.subviews.first { !$0.isHidden })
        close()
        open(.network, settings: false)
        let deadline = ContinuousClock.now + .seconds(2)
        try? await Task.sleep(for: .milliseconds(420))
        while started == 0 && ContinuousClock.now < deadline {
          try? await Task.sleep(for: .milliseconds(20))
        }
        precondition(hasOutsideMonitor)
        let collection = processTask
        close()
        await collection?.value
        print("expiry child", started, ended, "task", collection != nil)
        precondition(started == 1 && ended == 1)
        open(.sensors, settings: false)
        for metric in [Metric.charge, .fans, .charge] {
          model.setHover(metric, instant: true)
          side.displayIfNeeded()
        }
        let detailReleased = releasedProbe(side.detailSelection)
        let shellReleased = releasedProbe(side.contentView)
        model.setHover(nil, instant: true)
        try? await Task.sleep(for: .milliseconds(2300))
        print("expiry detail detached", side.contentView == nil, "selection", detailReleased(),
          "shell", shellReleased())
        precondition(side.contentView == nil && detailReleased())
        let released = hosts.values.map { releasedProbe($0) }
        try? await Task.sleep(for: .seconds(47))
        print("expiry active", mainPanel.isVisible, "hosts", hosts.count, "attached", hosts[.sensors]?.window === mainPanel,
          "released", released.filter { $0() }.count)
        precondition(mainPanel.isVisible && hosts.count == 1 && hosts[.sensors]?.window === mainPanel)
        precondition(released.count == 3 && released.filter { $0() }.count == 2)
        close()
        try? await Task.sleep(for: .seconds(47))
        print("expiry closed", hosts.count, "released", released.filter { $0() }.count)
        precondition(hosts.isEmpty && released.allSatisfy { $0() } && shellReleased())
        footprint("expired")
        precondition(detailReleased() && settingsReleased() && processTask == nil)
        holdForExpiry(false)
        print("expiry excluded hover callbacks", Sweep.external)
        print("idle hosts released")
      }
      // Give the runner a bounded interval to inspect this PID after teardown.
      try? await Task.sleep(for: .seconds(12))
    }

    private func inspectTemperatureGap() {
      guard let button = buttons[.sensors]?.button else { fatalError("Missing Sensors item") }
      let original = model.snapshot
      let last = model.latest["cpu"]
      defer {
        model.latest["cpu"] = last
        model.snapshot = original
        refresh()
      }
      model.latest["cpu"] = 55
      model.snapshot.thermal["cpu"] = 55
      refresh()
      guard let image = button.image else { fatalError("Missing temperature image") }
      precondition(button.toolTip?.hasSuffix("55°C") == true)
      model.snapshot.thermal["cpu"] = nil
      refresh()
      precondition(button.image === image && button.toolTip?.hasSuffix("55°C (last known)") == true)
      model.snapshot.thermal["cpu"] = 60
      refresh()
      precondition(button.image !== image && button.toolTip?.hasSuffix("60°C") == true)
      print("temperature menu retained image and recovered")
    }

    private func inspectNavigation() async {
      open(.memory, settings: true)
      for (index, module) in Module.allCases.enumerated() {
        let key = String(index + 1)
        guard
          let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mainPanel.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
            keyCode: 0)
        else { fatalError() }
        NSApp.sendEvent(event)
        mainPanel.contentView?.layoutSubtreeIfNeeded()
        let visible = mainPanel.contentView?.subviews.filter { !$0.isHidden } ?? []
        let correct =
          mainPanel.isVisible && model.current == module && !model.settings && visible.count == 1
          && visible.first?.frame == mainPanel.contentView?.bounds
        print("shortcut", index + 1, module, correct)
        try? await Task.sleep(for: .milliseconds(65))
      }
      for metric in [Metric.charge, .maximumCapacity, .cycleCount, .batteryTemperature, .fans] {
        model.setHover(metric, instant: true)
        side.displayIfNeeded()
        precondition(model.current == .sensors && model.hover == metric && side.isVisible)
        print("sensor detail", metric.id)
        if metric == .fans {
          await inspectFanSelection()
        }
      }
      close()
      trimViews()
      print("trimmed", hosts.isEmpty && side.contentView == nil)
      // Same requests as the tracking areas, without posting global events.
      requestPreparation(.network)
      let stale = pendingPreparation
      requestPreparation(.sensors)
      leave(.network)
      let current = pendingPreparation
      precondition(stale?.isCancelled == true && current != nil)
      await current?.value
      precondition(hosts.count == 1 && hosts[.sensors] != nil && !mainPanel.isVisible)
      requestPreparation(.memory)
      let crossed = pendingPreparation
      leave(.memory)
      precondition(crossed?.isCancelled == true)
      requestPreparation(.network)
      let bypassed = pendingPreparation
      open(.network, settings: false)
      precondition(bypassed?.isCancelled == true && mainPanel.isVisible)
      trimViews()
      precondition(hosts.count == 1 && hosts[.network]?.window === mainPanel)
      close()
      trimViews()
      precondition(hosts.isEmpty)
      print("preparation cancellation and active host retention passed")
    }

    // Opt-in only. Exercise WindowServer routing, including hover transfer and
    // first mouse. Never post a click unless the isolated fan panel is on top.
    private func inspectFanPointer() async {
      guard testing, CGPreflightPostEventAccess(), let original = CGEvent(source: nil)?.location,
        let top = NSScreen.screens.first?.frame.maxY else {
        print("pointer test unavailable")
        return
      }
      defer {
        CGWarpMouseCursorPosition(original)
        model.fans.stop()
        close()
      }
      func send(_ type: CGEventType, _ point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type,
          mouseCursorPosition: CGPoint(x: point.x, y: top - point.y),
          mouseButton: .left)?.post(tap: .cghidEventTap)
      }
      func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
      for (diagonal, interval) in [(false, 14), (true, 14), (true, 30)] {
        open(.sensors, settings: false)
        await pause(160)
        let origin = CGPoint(x: mainPanel.frame.midX, y: mainPanel.frame.maxY - 42)
        send(.mouseMoved, origin)
        await pause(250)
        guard model.hover == .fans, side.isVisible else {
          print("pointer fan entry failed", model.hover?.id ?? "none",
                mainPanel.isVisible, NSWindow.windowNumber(at: origin, belowWindowWithWindowNumber: 0) == mainPanel.windowNumber)
          return
        }
        let frame = side.frame
        let target = CGPoint(x: frame.midX, y: frame.maxY - 175)
        let edge = frame.midX < origin.x ? frame.maxX - 14 : frame.minX + 14
        for step in 1...24 {
          let f = CGFloat(step) / 24
          let x = diagonal ? origin.x + (target.x - origin.x) * f :
            origin.x + (edge - origin.x) * min(1, f * 2) + (target.x - edge) * max(0, f * 2 - 1)
          let y = origin.y + (target.y - origin.y) * (diagonal ? f : max(0, f * 2 - 1))
          send(.mouseMoved, CGPoint(x: x, y: y))
          await pause(interval)
        }
        await pause(300)
        let routed = NSWindow.windowNumber(at: target, belowWindowWithWindowNumber: 0) == side.windowNumber
        print("pointer diagonal", diagonal, "hover", model.hover?.id ?? "none", "visible", side.isVisible, "routed", routed)
        if routed && model.hover == .fans && side.isVisible && frame == side.frame
          && abs(NSEvent.mouseLocation.x - target.x) < 2 && abs(NSEvent.mouseLocation.y - target.y) < 2 {
          send(.leftMouseDown, target)
          await pause(interval == 30 ? 300 : 90)
          send(.leftMouseUp, target)
          await pause(300)
          print("pointer High center", model.fans.running == .high && side.isVisible)
          send(.mouseMoved, CGPoint(x: origin.x, y: mainPanel.frame.maxY - 70))
          await pause(260)
          print("pointer adjacent chart", model.hover?.id == "tTW0P")
        }
        model.fans.stop()
        close()
        await pause(120)
      }
    }

    private func inspectFanSelection() async {
      // These clicks are app-local. Keep an unrelated pointer crossing or
      // desktop click from replacing the fixture during the sequence.
      holdForExpiry(true)
      Sweep.suppressPointer = true
      defer {
        Sweep.suppressPointer = false
        holdForExpiry(false)
        print("fan excluded hover callbacks", Sweep.external)
      }
      let fans = model.fans
      func clickRow(_ index: Int, slider: Bool = false, x: CGFloat = 84, dy: CGFloat = 0) async {
        // Fan choices start below the title and live speeds. Stay inside the choice list.
        let row = FansView.rowHeight
        let fromTop = slider ? 96 + 4 * row : 63 + (CGFloat(index) + 0.5) * row + dy
        let point = CGPoint(x: x, y: side.frame.height - fromTop)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: side.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
        NSApp.sendEvent(mouse(.leftMouseDown))
        try? await Task.sleep(for: .milliseconds(90))
      }
      for dy: CGFloat in [10, 12, 15, -15] {
        await clickRow(2, x: 38, dy: dy)
        precondition(fans.running == .medium && side.isVisible)
        await clickRow(3)
      }
      await clickRow(2, x: 239)
      precondition(fans.running == .medium)
      await clickRow(1, x: 14, dy: 12)
      precondition(fans.running == .rules)
      model.setHover(nil)
      await clickRow(3, x: 228)
      try? await Task.sleep(for: .milliseconds(170))
      precondition(fans.running == .high && side.isVisible)
      print("fan row edges and delayed dismissal passed")
      model.setHover(.fans, instant: true)
      side.displayIfNeeded()
      for index in 0..<2 {
        await clickRow(3)
        precondition(fans.profile == .high && fans.checkedProfile(model.snapshot) == .high)
        precondition(fans.running == .high)
        if index == 1 {
          await clickRow(2)
          precondition(fans.running == .medium)
        }
        if index == 1 {
          await clickRow(0, slider: true)
          precondition(fans.profile == .custom && fans.targets.right == 4558)
          print("slider entered custom")
          await clickRow(2)
          precondition(fans.running == .medium)
        }
        model.snapshot.thermal["F0Md"] = 0
        model.snapshot.thermal["F1Md"] = 0
        await clickRow(0, x: index == 0 ? 36 : 236, dy: 13)
        precondition(fans.profile == .system)
        precondition(!fans.busy)
        try? await Task.sleep(for: .milliseconds(180))
        precondition(fans.label(model.snapshot) == Fans.Profile.system.rawValue && fans.message.isEmpty)
        precondition(fans.checkedProfile(model.snapshot) == .system)
        print("system retained", mainPanel.isVisible && side.isVisible && model.hover == .fans)
      }
      print("fan selection and reset passed")
    }

    // Inject mouse events only into ECR's own windows. Never move the system pointer.
    private func inspectButtonEvents() async {
      for module in [Module.network, .memory, .sensors, .sensors, .memory, .network] {
        guard let button = buttons[module]?.button, let window = button.window else {
          fatalError("Missing native button")
        }
        let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let toggle = model.current == module && mainPanel.isVisible
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
          NSEvent.mouseEvent(
            with: type, location: center, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
        NSApp.sendEvent(mouse(.leftMouseDown))
        mainPanel.displayIfNeeded()
        let correct =
          toggle
          ? !mainPanel.isVisible && model.current == nil
          : mainPanel.isVisible && model.current == module && !model.settings
        if !toggle {
          precondition(mainPanel.contentView?.subviews.filter { !$0.isHidden } == [hosts[module]!])
          let layer = mainPanel.contentView?.layer
          precondition(layer?.masksToBounds == true && layer?.cornerRadius == PanelGlass.cornerRadius)
        }
        print("mouse event", module, toggle ? "close" : "open", correct)
        try? await Task.sleep(for: .milliseconds(100))
      }
      close()
    }

    // Separate opening, changing digits and cores entering/leaving sleep.
    // Runs without a live sampler or external mouse input.
    private func sensorUpdates() async {
      var sample = Snapshot()
      sample.battery = Battery(charge: 85, maximum: 91, cycles: 250)
      for metric in SensorsView.list { sample.thermal[String(metric.id.dropFirst())] = 54 }
      sample.thermal["FNum"] = 2
      model.ingest(sample)
      Sweep.active = true
      defer { close(); Sweep.active = false }
      guard let button = buttons[.sensors]?.button, let action = button.action else {
        fatalError("Missing Sensors button")
      }
      var timings = [UInt64]()
      for index in 0...40 {
        let start = DispatchTime.now().uptimeNanoseconds
        precondition(button.sendAction(action, to: button.target))
        mainPanel.contentView?.layoutSubtreeIfNeeded()
        mainPanel.displayIfNeeded()
        let latency = DispatchTime.now().uptimeNanoseconds - start
        if index == 0 { print("sensor cold ms", Double(latency) / 1e6) }
        else { timings.append(latency) }
        try? await Task.sleep(for: .milliseconds(40))
        if index != 40 {
          close()
          try? await Task.sleep(for: .milliseconds(25))
        }
      }
      print("sensor reopen ms", Sweep.stats(timings))
      for workload in ["stable", "digits", "sleep"] {
        Sweep.counts = [:]
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        for index in 0..<100 {
          sample.date = .now
          if workload == "digits" {
            for key in Thermal.efficiency + Thermal.performance + Thermal.gpu {
              sample.thermal[key] = Double(40 + index % 32)
            }
          } else if workload == "sleep" {
            sample.thermal["Tp01"] = index.isMultiple(of: 2) ? nil : 43
          }
          model.ingest(sample)
          refresh()
          mainPanel.contentView?.layoutSubtreeIfNeeded()
          mainPanel.displayIfNeeded()
          try? await Task.sleep(for: .milliseconds(20))
        }
        let elapsed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
        print("sensor updates", workload, "cpuMS", Double(elapsed) / 1e6, Sweep.counts)
        precondition(Sweep.counts["Line"] == nil && Sweep.counts["SensorsView"] == nil)
        if workload == "stable" { precondition(Sweep.counts["Strip"] == nil) }
      }
      print("sensor updates complete", Sweep.external)
    }

    private func sweep() async {
      var sample = Snapshot()
      sample.battery = Battery(charge: 85, maximum: 91, cycles: 250)
      let list = SensorsView.list
      for metric in list { sample.thermal[String(metric.id.dropFirst())] = 54 }
      for key in ["F0Ac", "F1Ac", "F0Md", "F1Md"] { sample.thermal[key] = 0 }
      model.ingest(sample)
      open(.sensors, settings: false)
      let show = model.showSide
      model.showSide = { metric in
        Sweep.count("commit")
        let start = DispatchTime.now().uptimeNanoseconds
        if let metric, let entry = Sweep.entry {
          precondition(metric == entry.metric)
          Sweep.delays.append(start - entry.time)
        }
        show?(metric)
        Sweep.callbacks.append(DispatchTime.now().uptimeNanoseconds - start)
      }
      defer {
        model.showSide = show
        Sweep.pointer = nil
        Sweep.active = false
      }
      Sweep.active = true
      func ticks(_ label: String) async {
        try? await Task.sleep(for: .milliseconds(180))
        Sweep.counts = [:]
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let wakes = interruptWakeups()
        for i in 1...10 {
          sample.date = .now
          sample.rates = ["en0": Pair(incoming: Double(i), outgoing: 1)]
          model.ingest(sample)
          refresh()
          try? await Task.sleep(for: .milliseconds(45))
        }
        let cost = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
        print("ticks", label, Sweep.counts, "cpuMS", Double(cost) / 1e6,
          "interrupt-wakeups", interruptWakeups() - wakes)
        for name in ["MemoryView", "NetworkView", "RatePlot", "DetailChart"] { precondition(Sweep.counts[name] == nil) }
        if label == "closed" { precondition(Sweep.counts["SensorsView"] == nil) }
      }
      await ticks("prepared")
      for pass in 0...1 {
        if pass == 1 {
          for module in [Module.network, .memory, .sensors] { open(module, settings: false) }
          await ticks("cached")
        }
        if let safe = mainPanel.screen?.visibleFrame {
          mainPanel.setFrameOrigin(NSPoint(x: pass == 0 ? safe.minX + 4 : safe.maxX - mainPanel.frame.width - 4, y: mainPanel.frame.minY))
        }
        let start = ContinuousClock.now
        Sweep.enter(model, list.last!)
        while model.hover == nil && ContinuousClock.now - start < .seconds(1) {
          try? await Task.sleep(for: .milliseconds(2))
        }
        precondition(model.hover == list.last && model.readings.detail.date == sample.date && side.isVisible)
        print("sweep first commit", pass, start.duration(to: .now))
        try? await Task.sleep(for: .milliseconds(100))
        for (count, dwell, live) in [(21, 12, false), (36, 16, false), (36, 42, false), (63, 50, false), (63, 50, true), (36, 125, true)] {
          Sweep.counts = [:]
          Sweep.handlers = []
          Sweep.delays = []
          Sweep.callbacks = []
          let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let wakes = interruptWakeups()
          var previous = model.hover!
          let offset = (list.firstIndex(of: previous)! + 2) % list.count
          var nextSample = ContinuousClock.now + .seconds(1)
          for i in 0..<count {
            let index = (i + offset) % list.count
            let m = list[index]
            Sweep.pointer = NSPoint(x: mainPanel.frame.midX, y: mainPanel.frame.maxY - CGFloat(60 + 18 * index))
            Sweep.enter(model, m, leaving: previous)
            precondition(model.rows.light(m, .line).lit)
            if dwell == 42 { Sweep.pointer?.y -= 9 }
            previous = m
            if live && ContinuousClock.now >= nextSample {
              sample.date = .now
              model.ingest(sample)
              refresh()
              nextSample = .now + .seconds(1)
            }
            try? await Task.sleep(for: .milliseconds(dwell))
          }
          try? await Task.sleep(for: .milliseconds(120))
          let elapsed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
          print("sweep", pass, count, dwell, live ? "live" : "frozen", "cpuMS", Double(elapsed) / 1e6, "hosts", hosts.count, Sweep.counts)
          let commits = Sweep.delays.count
          precondition(Sweep.handlers.count == count && commits > 0)
          print("sweep cost", "cpuMS/100-entries", Double(elapsed) / 1e4 / Double(count),
            "cpuMS/100-charts", Double(elapsed) / 1e4 / Double(commits),
            "interrupt-wakeups", interruptWakeups() - wakes)
          print("sweep ms p50/p95/max", "handler", Sweep.stats(Sweep.handlers),
            "entry-to-commit", Sweep.stats(Sweep.delays), "side-callback", Sweep.stats(Sweep.callbacks))
          if !live {
            precondition(Sweep.counts["Line"] == nil && Sweep.counts["Strip"] == nil)
            precondition(Sweep.counts["LineBackground"] == nil)
          }
          if model.hover != previous || !side.isVisible {
            print("failure sweep", previous.id, model.hover?.id ?? "none", side.isVisible, mainPanel.screen != nil)
            preconditionFailure()
          }
        }
        model.setHover(nil, instant: true)
      }
      close()
      await ticks("closed")
      if CommandLine.arguments.contains("--chart-images") {
        model.showSide = show
        let folder = URL(filePath: ".build/chart-images", directoryHint: .isDirectory)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, metric) in [list[0], list[1], .charge].enumerated() {
          if index == 0 || index == 2 { open(.sensors, settings: false) }
          model.period = index == 1 ? .day : .hour
          model.setHover(metric, instant: true)
          try? await Task.sleep(for: .milliseconds(150))
          let host = side.contentView!
          let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
          host.cacheDisplay(in: host.bounds, to: rep)
          print("chart image", index, side.backingScaleFactor, Locale.current.identifier)
          try! rep.representation(using: .png, properties: [:])!.write(
            to: folder.appending(path: "chart-\(index).png"))
          if index > 0 { close() }
        }
      }
      trimViews()
      print("sweep complete", "excluded physical callbacks", Sweep.external)
    }

    private func interruptWakeups() -> UInt64 {
      var info = task_power_info_data_t()
      var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
      let status = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO), $0, &count)
        }
      }
      precondition(status == KERN_SUCCESS)
      return info.task_interrupt_wakeups
    }

    private func footprint(_ label: String) {
      var info = task_vm_info_data_t()
      var count = mach_msg_type_number_t(
        MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
      let status = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      precondition(status == KERN_SUCCESS)
      print("footprint", label, Double(info.phys_footprint) / 1_048_576,
        "resident", Double(info.resident_size) / 1_048_576)
    }

    private func runBenchmark() async {
      // Exercise all tiers without loading personal history.
      func fill() -> History {
        var data = History()
        var snapshot = Snapshot()
        snapshot.battery = Battery(charge: 85, maximum: 91, cycles: 250)
        snapshot.memory.raw = ["wired": 4e9, "active": 10e9, "compressed": 6e9, "swap": 1e9]
        snapshot.thermal = Dictionary(
          uniqueKeysWithValues: (SensorsView.list + [.batteryTemperature]).map {
            (String($0.id.dropFirst()), 54.0)
          })
        for sensor in ["F0Ac", "F1Ac", "VP0R", "PSTR", "IPBR", "TH0x", "hot", "gpu"] {
          snapshot.thermal[sensor] = 42
        }
        // Keep the last sample between hour boundaries. Exactly on the hour
        // both endpoints fit, giving 721 hourly points instead of 720.
        let now = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) + 0.5)
        for (step, count) in [(3600, 721), (60, 1441), (6, 601), (1, 302)] {
          for i in (1...count).reversed() {
            snapshot.date = now.addingTimeInterval(-Double(step * i))
            snapshot.thermal["cpu"] = Double(40 + i % 32)
            snapshot.rates = ["en0": Pair(incoming: Double(i * 2345), outgoing: Double(i * 125))]
            data.record(snapshot)
          }
        }
        return data
      }
      mainPanel.alphaValue = 0
      side.alphaValue = 0
      mainPanel.ignoresMouseEvents = true
      side.ignoresMouseEvents = true
      footprint("idle")
      let begin = ContinuousClock.now
      model.history = fill()
      print("fill", begin.duration(to: .now))
      try? await Task.sleep(for: .milliseconds(450))
      print(
        "buckets", model.history.recent.count, model.history.minutes.count,
        model.history.hours.count)
      footprint("history")
      if CommandLine.arguments.contains("--sensor-updates") {
        precondition(CommandLine.arguments.contains("--sweep"))
        await sensorUpdates()
        return
      }
      if CommandLine.arguments.contains("--pointer-frames") {
        mainPanel.alphaValue = 1
        side.alphaValue = 1
        mainPanel.ignoresMouseEvents = false
        side.ignoresMouseEvents = false
        await inspectFrames()
        return
      }
      if CommandLine.arguments.contains("--fixed-history") {
        precondition(CommandLine.arguments.contains("--sweep") && CommandLine.arguments.contains("--endurance"))
        var sample = Snapshot()
        sample.battery = Battery(charge: 85, maximum: 91, cycles: 250)
        sample.thermal = ["F0Md": 0, "F1Md": 0, "F0Ac": 2300, "F1Ac": 2400, "cpu": 55]
        sample.memory.raw = ["wired": 4e9, "active": 10e9, "compressed": 6e9]
        model.snapshot = sample
        let revision = model.history.revision
        await inspectMemory()
        precondition(model.history.revision == revision)
        return
      }
      if CommandLine.arguments.contains("--storage") {
        let collector = Collector()
        func descriptors() -> Int { (0..<1024).filter { fcntl(Int32($0), F_GETFD) >= 0 }.count }
        var initial = 0
        for round in 0...120 {
          if round.isMultiple(of: 4) {
            let child = Task { await collector.read("/bin/sleep", ["5"], timeout: .seconds(6)) }
            try? await Task.sleep(for: .milliseconds(20))
            child.cancel()
            let result = await child.value
            precondition(result == nil)
          }
          let output = await collector.read("/usr/bin/printf", ["ok"], timeout: .seconds(2))
          precondition(output == Data("ok".utf8))
          if round == 0 { initial = descriptors() }
        }
        let final = descriptors()
        print("storage descriptors", initial, final)
        precondition(final <= initial + 2)
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let reference = model.history.live.last!.time
        for _ in 0..<3 {
          let start = ContinuousClock.now
          try! model.history.save(to: file, at: reference)
          let saved = ContinuousClock.now
          let restored = History.load(from: file, at: reference)
          let read = ContinuousClock.now
          precondition(restored.recent.count == 601 && restored.minutes.count == 1441 && restored.hours.count == 720)
          print("storage", start.duration(to: saved), saved.duration(to: read))
          footprint("restored")
        }
        return
      }
      if CommandLine.arguments.contains("--idle") {
        let start = ContinuousClock.now
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        for minute in 1...30 {
          do { try await Task.sleep(until: start + .seconds(60 * minute), clock: .continuous) }
          catch { return }
          let cost = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
          print("idle minute", minute, "cpuMS", Double(cost) / 1e6, "hosts", hosts.count)
          footprint("minute")
          precondition(hosts.isEmpty && !mainPanel.isVisible && !side.isVisible && processTask == nil)
          precondition(model.history.live.count <= History.ratePlotCapacity)
        }
        print("idle complete")
        return
      }
      if CommandLine.arguments.contains("--sweep") {
        await sweep()
        return
      }
      let menu: [(Module, Metric, Metric)] = [
        (.network, Metric("up", "Upload", .speed), Metric("down", "Download", .speed)),
        (
          .memory, Metric("pressure", "Pressure", .percent), Metric("used", "Memory Used", .percent)
        ),
        (
          .sensors, Metric("tcpu", "CPU Core Average", .degrees),
          Metric("tPSTR", "Total Power", .watts)
        ),
      ]
      for round in 1...20 {
        for (module, first, next) in menu {
          if round == 1 && CommandLine.arguments.contains("--prepared") {
            let start = ContinuousClock.now
            prepare(module)
            print("prepare", module, start.duration(to: .now))
            try? await Task.sleep(for: .milliseconds(100))
          }
          guard let button = buttons[module]?.button, let action = button.action else {
            fatalError("Missing button")
          }
          let start = ContinuousClock.now
          precondition(button.sendAction(action, to: button.target))
          mainPanel.contentView?.layoutSubtreeIfNeeded()
          mainPanel.displayIfNeeded()
          print("timing", round, module, start.duration(to: .now))
          guard mainPanel.isVisible && model.current == module && !model.settings else {
            print("failure open", round, module, model.current?.rawValue ?? "none", mainPanel.isVisible, mainPanel.screen != nil)
            preconditionFailure()
          }
          try? await Task.sleep(for: .milliseconds(70))
          for (kind, metric) in [("chart", first), ("next", next)] {
            let start = ContinuousClock.now
            model.setHover(metric, instant: true)
            side.contentView?.layoutSubtreeIfNeeded()
            side.displayIfNeeded()
            print("timing", round, kind, start.duration(to: .now))
            guard side.isVisible && model.hover == metric else {
              print("failure detail", round, module, metric.id, model.hover?.id ?? "none", side.isVisible, mainPanel.screen != nil)
              preconditionFailure()
            }
            try? await Task.sleep(for: .milliseconds(25))
          }
        }
        if round.isMultiple(of: 5) { footprint("switch") }
      }
      close()
      try? await Task.sleep(for: .seconds(1))
      footprint("closed")
      trimViews()
      try? await Task.sleep(for: .seconds(1))
      footprint("trimmed")
    }
  }

  @MainActor enum Sweep {
    static var pointer: NSPoint?
    static var active = false
    static var suppressPointer = false
    static var external = 0
    static var injecting = false
    static var entry: (metric: Metric, time: UInt64)?
    static var handlers: [UInt64] = []
    static var delays: [UInt64] = []
    static var callbacks: [UInt64] = []

    static func stats(_ times: [UInt64]) -> String {
      guard !times.isEmpty else { return "n/a" }
      let sorted = times.sorted()
      let p95 = sorted[(sorted.count * 95 + 99) / 100 - 1]
      let median = (Double(sorted[(sorted.count - 1) / 2]) + Double(sorted[sorted.count / 2])) / 2
      return String(format: "%.3f/%.3f/%.3f", median / 1e6, Double(p95) / 1e6, Double(sorted.last!) / 1e6)
    }

    static func enter(_ model: Monitor, _ metric: Metric, leaving old: Metric? = nil) {
      let start = DispatchTime.now().uptimeNanoseconds
      entry = (metric, start)
      injecting = true
      defer { injecting = false }
      if let old { model.hoverRow(old, false) }
      model.hoverRow(metric, true)
      handlers.append(DispatchTime.now().uptimeNanoseconds - start)
    }
    static var counts = [String: Int]()
    static func count(_ name: String) {
      if active { counts[name, default: 0] += 1 }
    }
  }
#endif
