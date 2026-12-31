#if DEBUG
  import SwiftUI

  extension Application {
    func inspect() async {
      let sampler = Sampler()
      model.history = Legacy.load()
      for point in model.history.recent.suffix(100) {
        point.values.forEach { id, value in
          guard id.hasPrefix("t") else { return }
          model.latest[String(id.dropFirst())] = value
        }
      }
      let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(
        path: ".build/inspection")
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for _ in 0..<3 {
        let s = await sampler.sample()
        model.ingest(s)
        print(
          StatusStrip(model).items.map(\.labels), s.thermal["F0Ac"] ?? 0, s.thermal["F1Ac"] ?? 0,
          s.memory.pressurePercent, s.interfaces["en0"] ?? Pair())
        try? await Task.sleep(for: .seconds(1))
      }
      print(
        "history", model.history.recent.count, model.history.minutes.count,
        model.history.hours.count)
      print("services", model.snapshot.services.count)
      do {
        let file = folder.appending(path: "test.plist")
        try model.history.save(to: file)
        print("reloaded", History.load(from: file).minutes.count)
      } catch { print(error) }
      model.memoryProcesses = await MemoryRanking().memoryLeaders()
      let network = NetworkTasks()
      let before = await network.read()
      try? await Task.sleep(for: .seconds(1))
      let after = await network.read()
      model.netProcesses = after.map { key, v in TaskUsage(id: key, io: v.since(before[key])) }
        .sorted { $0.io.incoming > $1.io.incoming }
      print("nettop", model.netProcesses.count)
      for module in Module.allCases {
        let size = Self.size(module, settings: false)
        snapshot(
          PanelView(module: module, settings: false).environment(model), size, module.rawValue,
          folder)
      }
      snapshot(
        PanelView(module: .sensors, settings: true).environment(model),
        Self.size(.sensors, settings: true), "Settings", folder)
      snapshot(
        SideView(metric: .fans).environment(model), CGSize(width: 258, height: 453), "Fans", folder)
      snapshot(
        SideView(metric: Metric("tcpu", "CPU Core Average", .degrees)).environment(model),
        CGSize(width: 600, height: 500), "Graph", folder)
      snapshot(
        SideView(metric: Metric("used", "Memory Used", .percent)).environment(model),
        CGSize(width: 600, height: 500), "Stack", folder)
      let image = StatusStrip(model).image
      image.isTemplate = false
      snapshot(Image(nsImage: image).colorInvert().background(.blue), image.size, "Bar", folder)
    }
    private func snapshot<V: View>(_ view: V, _ size: CGSize, _ name: String, _ folder: URL) {
      let rect = CGRect(origin: .zero, size: size)
      let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
      w.appearance = NSAppearance(named: .darkAqua)
      let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
      host.sizingOptions = []
      w.contentView = host
      host.layoutSubtreeIfNeeded()
      w.displayIfNeeded()
      guard let rep = host.bitmapImageRepForCachingDisplay(in: rect) else { return }
      host.cacheDisplay(in: rect, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(
        to: folder.appending(path: name + ".png"))
    }
  }
#endif
