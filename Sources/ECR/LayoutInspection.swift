#if DEBUG
  import SwiftUI

  extension Application {
    // Exercise the real scroll views with deterministic, non-personal data.
    func inspectLayout() async {
      let gallery = CommandLine.arguments.contains("--gallery")
      let folder = URL(filePath: FileManager.default.currentDirectoryPath)
        .appending(path: gallery ? ".build/gallery-images" : ".build/layout")
      try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var tasks = (1...5).map {
        TaskUsage(
          id: "Long Application Name Helper.\(-$0)", memory: 2_400_000_000,
          io: Pair(incoming: 107_000_000, outgoing: 101_000_000))
      }
      if gallery {
        tasks = (1...5).map {
          TaskUsage(id: "Demo \($0).\(-$0)", memory: 2.4e9 / Double($0),
            io: Pair(incoming: 12e6 / Double($0), outgoing: 450e3 / Double($0)))
        }
      }
      model.current = .network
      model.options.publicIPEnabled = true
      model.isolatedIPLookup = { PublicIP(ip: gallery ? "203.0.113.42" : "2001:0db8:1234:5678:abcd:ef01:2345:6789", country: "DE") }
      await model.refreshPublicIP()?.value
      model.current = nil
      model.memoryProcesses = tasks
      model.netProcesses = tasks
      var s = Snapshot()
      s.services = [
        "en0": "Wi-Fi", "en4": "Ethernet Adapter (en4)", "en5": "Ethernet Adapter (en5)",
        "en6": "Ethernet Adapter (en6)", "bridge0": "Thunderbolt Bridge",
        "en7": "USB Tether", "utun1": "VPN",
      ]
      s.addresses = ["en0": "192.0.2.1"]
      s.thermal = Dictionary(
        uniqueKeysWithValues: (SensorsView.list + [.batteryTemperature]).map {
          (String($0.id.dropFirst()), 55.0)
        })
      s.thermal.merge([
        "battery": 34, "F0Ac": 2329, "F1Ac": 2499, "F0Tg": 2317, "F1Tg": 2502, "F0Md": 0, "F1Md": 0,
        "TH0x": 41, "PSTR": 102.46, "VP0R": 11.67, "IPBR": 1.03,
      ]) { _, new in new }
      s.memory = Memory(
        raw: [
          "wired": 4e9, "compressed": 7e9, "active": 10e9, "files": 7e9,
          "free": 1e9, "inactive": 9e9, "anonymous": 12e9, "swap": 1e9, "swapTotal": 2e9,
        ], total: 32e9)
      s.battery = Battery(charge: 100, maximum: 91, cycles: 1234)
      if gallery {
        for key in s.thermal.keys.sorted() where s.thermal[key] == 55 {
          s.thermal[key] = Double(44 + key.utf8.reduce(0) { $0 + Int($1) } % 18)
        }
      }
      for i in 0..<150 {
        s.date = .now.addingTimeInterval(Double(i - 149))
        s.rates = [
          "en0": Pair(
            incoming: 104e6 + Double(i % 11) * 3e6,
            outgoing: 104e6 + Double(i % 7) * 5e6)
        ]
        if gallery {
          let t = Double(i)
          s.rates["en0"] = Pair(
            incoming: 25e6 + 12e6 * sin(t / 9) + Double(i * i % 13) * 1e6,
            outgoing: 4e6 + 2e6 * cos(t / 6) + Double(i * i % 17) * 0.15e6)
        }
        model.ingest(s)
      }
      let board = NSPasteboard.withUniqueName()
      defer { board.releaseGlobally() }
      await measure(
        PanelView(module: .network, settings: false).environment(model)
          .environment(\.addressPasteboard, board),
        Self.size(.network, settings: false), "Network", folder
      ) { window in
        guard let local = s.addresses["en0"], let remote = self.model.publicIP?.ip else {
          preconditionFailure("Missing mock address")
        }
        for (y, address) in [(111, local), (62, remote), (62, remote)] {
          let before = board.changeCount
          await self.click(window, x: 32, fromTop: CGFloat(y))
          precondition(board.changeCount != before && board.string(forType: .string) == address)
        }
      }
      for module in [Module.memory, .sensors] {
        await measure(
          PanelView(module: module, settings: false).environment(model),
          Self.size(module, settings: false), module.rawValue, folder)
      }
      model.options.panelTint = .iris
      model.options.transparency = 0
      model.cache.message = "Cannot purge cache. Check authorization."
      await measure(
        PanelView(module: .memory, settings: false).environment(model),
        Self.size(.memory, settings: false), "CacheStatus", folder)
      model.cache.message = ""
      model.options.transparency = 1
      if let data = try? Data(contentsOf: URL(filePath: "Resources/Info.plist")),
        let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
      {
        model.updates.version = info["CFBundleShortVersionString"] as? String
      }
      await measure(
        PanelView(module: .memory, settings: true).environment(model),
        Self.size(.memory, settings: true), "Settings", folder
      ) { window in
        await self.click(window, x: 260, fromTop: 111)
        precondition(self.model.options.temperatureUnit == .fahrenheit)
      }
      await measure(
        PanelView(module: .sensors, settings: false).environment(model),
        Self.size(.sensors, settings: false), "Fahrenheit", folder)
      model.fans.simulateSetup(false)
      await measure(
        SideView(metric: .fans).environment(model), FansView.panelSize, "FanSetup", folder)
      model.fans.simulateSetup(true)
      model.fans.select(.high)
      s.thermal["F0Md"] = 1
      s.thermal["F1Md"] = 1
      model.ingest(s)
      await measure(
        SideView(metric: .fans).environment(model), FansView.panelSize, "FanHigh", folder)
      model.fans.select(.rules)
      await measure(
        SideView(metric: .fans).environment(model), FansView.panelSize, "FanRules", folder)
      await measure(SideView(metric: .fans).environment(model),
        CGSize(width: FansView.panelSize.width, height: 210), "ShortFans", folder)
      model.fans.select(.system)
      model.fans.message = ""
      s.thermal["F0Md"] = 0
      s.thermal["F1Md"] = 0
      model.ingest(s)
      model.fans.adjust(leftFan: true, rpm: 3900, snapshot: s)
      model.fans.adjust(leftFan: false, rpm: 5100, snapshot: s)
      model.fans.commitAdjustment()
      s.thermal["F0Md"] = 1
      s.thermal["F1Md"] = 1
      model.ingest(s)
      await measure(
        SideView(metric: .fans).environment(model), FansView.panelSize, "Fans", folder)
      model.fans.stop()
      var desktop = s
      desktop.battery = Battery()
      desktop.thermal = s.thermal.filter { !$0.key.hasPrefix("F1") && !["battery", "IPBR"].contains($0.key) }
      desktop.thermal.merge(["FNum": 1, "F0Mn": 1200, "F0Mx": 5200, "F0Md": 0]) { _, new in new }
      let mini = Monitor(isolated: true)
      mini.ingest(desktop)
      await measure(PanelView(module: .sensors, settings: false).environment(mini),
        Self.size(.sensors, settings: false, hardware: mini), "Desktop", folder)
      await measure(SideView(metric: .fans).environment(mini),
        FansView.singlePanelSize, "SingleFan", folder)
      mini.fans.simulateSetup(false)
      await measure(SideView(metric: .fans).environment(mini),
        FansView.singlePanelSize, "SingleSetup", folder)
      let laptop = Monitor(isolated: true)
      s.thermal = s.thermal.filter { !$0.key.hasPrefix("F") }
      laptop.ingest(s)
      await measure(PanelView(module: .sensors, settings: false).environment(laptop),
        Self.size(.sensors, settings: false, hardware: laptop), "Fanless", folder)
      await measure(
        PanelView(module: .memory, settings: false).environment(model),
        CGSize(width: 275, height: 320), "Short", folder)
    }

    // In-process events only. Never move the pointer or send input to another app.
    private func click(_ window: Flyout, x: CGFloat, fromTop: CGFloat) async {
      func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: window.frame.height - fromTop),
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
      }
      NSApp.postEvent(event(.leftMouseUp), atStart: true)
      NSApp.sendEvent(event(.leftMouseDown))
      try? await Task.sleep(for: .milliseconds(80))
    }

    private func measure<V: View>(_ view: V, _ size: CGSize, _ name: String, _ folder: URL,
      interact: ((Flyout) async -> Void)? = nil) async {
      FansView.measuredSize = nil
      PanelView.measuredSize = nil
      let rect = CGRect(origin: .zero, size: size)
      let window = Flyout()
      window.setContentSize(size)
      let host = NSHostingView(rootView: view)
      host.sizingOptions = []
      host.safeAreaRegions = []
      window.contentView = host
      if interact != nil {
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
      }
      defer { window.orderOut(nil) }
      host.layoutSubtreeIfNeeded()
      try? await Task.sleep(for: .milliseconds(80))
      await interact?(window)
      host.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      func scroll(_ view: NSView) -> NSScrollView? {
        if let result = view as? NSScrollView { return result }
        for child in view.subviews {
          if let result = scroll(child) { return result }
        }
        return nil
      }
      let fittingFan = ["Fans", "FanSetup", "FanHigh", "FanRules", "SingleFan", "SingleSetup"].contains(name)
      if let v = scroll(host), let content = v.documentView {
        precondition(!fittingFan, "Unexpected scroll container for \(name)")
        precondition(content.frame.width <= v.contentView.bounds.width, "Horizontal overflow in \(name)")
        print("layout", name, content.frame.height, v.contentView.bounds.height)
        if name == "ShortFans" || name == "Short" {
          let start = v.documentVisibleRect
          let bottom = content.isFlipped ? content.bounds.maxY - 1 : content.bounds.minY
          content.scrollToVisible(CGRect(x: 0, y: bottom, width: 1, height: 1))
          let end = v.documentVisibleRect
          precondition(start != end && end.minY <= bottom && end.maxY >= bottom)
          content.scrollToVisible(start)
          precondition(abs(v.documentVisibleRect.minY - start.minY) <= 1)
          print("scroll round trip", name)
        }
      } else if fittingFan, let measured = FansView.measuredSize {
        precondition(measured.width <= size.width && measured.height <= size.height)
        print("layout", name, measured.height, size.height)
      } else if let measured = PanelView.measuredSize, name != "Settings" {
        let viewport = size.height - 50
        precondition(measured.width <= size.width && measured.height <= viewport)
        print("layout", name, measured.height, viewport)
      } else {
        print("Missing scroll view", name)
      }
      let rep = host.bitmapImageRepForCachingDisplay(in: rect)!
      host.cacheDisplay(in: rect, to: rep)
      precondition(!window.isOpaque && window.backgroundColor.alphaComponent == 0)
      precondition(host.layer?.masksToBounds == true && host.layer?.cornerRadius == 20)
      for x in [0, rep.pixelsWide - 1] {
        for y in [0, rep.pixelsHigh - 1] {
          precondition(rep.colorAt(x: x, y: y)?.alphaComponent == 0, "Opaque corner in \(name)")
        }
      }
      try! rep.representation(using: .png, properties: [:])!.write(
        to: folder.appending(path: name + ".png"))
    }
  }
#endif
