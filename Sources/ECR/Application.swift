import SwiftUI

@MainActor final class Flyout: NSPanel {
  override var canBecomeKey: Bool { true }
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    level = .popUpMenu
    animationBehavior = .none
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    isReleasedWhenClosed = false
    hasShadow = true
    hidesOnDeactivate = false
    acceptsMouseMovedEvents = true
    appearance = NSAppearance(named: .darkAqua)
    isOpaque = false
    backgroundColor = .clear
  }
  override var contentView: NSView? {
    didSet {
      guard let view = contentView else { return }
      // Include the native glass backdrop in the mask, even when swapping cached hosts.
      view.wantsLayer = true
      view.layer?.cornerCurve = .continuous
      view.layer?.cornerRadius = PanelGlass.cornerRadius
      view.layer?.masksToBounds = true
    }
  }

  // AppKit keeps dependency records for successive root views. Reuse
  // the empty hosting shell across visits but release its entire SwiftUI tree.
  private var shell: NSHostingView<SideRoot?>?

  #if DEBUG
    var detailSelection: AnyObject? { shell?.rootView?.selection }
  #endif

  func clearDetail(discardShell: Bool = false) {
    if let shell, shell.rootView != nil {
      shell.rootView = nil
      shell.layoutSubtreeIfNeeded()
    }
    if contentView != nil { contentView = nil }
    if discardShell { shell = nil }
  }

  func display(_ metric: Metric, model: Monitor, at rect: CGRect) {
    // Rebind the current graph instead of rebuilding its entire SwiftUI hierarchy.
    if frame.size == rect.size {
      if frame.origin != rect.origin { setFrameOrigin(rect.origin) }
    } else {
      setFrame(rect, display: false)
    }
    if let selection = shell?.rootView?.selection {
      selection.update(metric, generation: model.rows.generation)
    } else {
      let selection = SideSelection(metric, generation: model.rows.generation)
      let root = SideRoot(model: model, selection: selection)
      let host: NSHostingView<SideRoot?>
      if let shell {
        host = shell
        host.rootView = root
      } else {
        host = NSHostingView(rootView: Optional(root))
        host.sizingOptions = []
        host.safeAreaRegions = []
        shell = host
      }
      host.frame = CGRect(origin: .zero, size: rect.size)
      contentView = host
    }
    if !isVisible { orderFrontRegardless() }
  }
}

@main @MainActor final class Application: NSObject, NSApplicationDelegate {
  #if DEBUG
    private var holdingTestPanel = false
    private var excludedClicks = 0
    let model = Monitor(
      isolated: CommandLine.arguments.contains("--panels")
        || CommandLine.arguments.contains("--layout")
        || CommandLine.arguments.contains("--inspect"))
  #else
    let model = Monitor()
  #endif
  private var buttons: [Module: NSStatusItem] = [:]
  private var hosts: [Module: NSView] = [:]
  private weak var activeButton: NSStatusBarButton?
  private var processTask: Task<Void, Never>?
  private var strip: StatusStrip?
  private let mainPanel = Flyout()
  private let primaryContainer = NSView(frame: .zero)
  private let side = Flyout()
  private let outside = OutsideClicks()
  private var local: Any?
  private var updateTask: Task<Void, Never>?
  private var periods = [Module: Period]()
  private var testing = false
  private var expiry = PanelExpiry()
  private var preparation: Task<Void, Never>?
  private var preparing: Module?
  private var eviction: Task<Void, Never>?
  private var detailEviction: Task<Void, Never>?
  private var pressure: (any DispatchSourceMemoryPressure)?

  static func main() {
    let app = NSApplication.shared
    let delegate = Application()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    #if DEBUG
      if CommandLine.arguments.contains("--layout") {
        testing = true
        Task {
          await inspectLayout()
          NSApp.terminate(nil)
        }
        return
      }
      if CommandLine.arguments.contains("--inspect") {
        testing = true
        Task {
          await inspect()
          NSApp.terminate(nil)
        }
        return
      }
    #endif
    #if DEBUG
      testing = CommandLine.arguments.contains("--panels")
    #endif
    if !testing { model.updates.start() }
    model.rebuild = { [weak self] in self?.refresh() }
    model.navigate = { [weak self] module, settings in
      self?.open(module ?? .sensors, settings: settings)
    }
    model.dismiss = { [weak self] in self?.close() }
    model.showSide = { [weak self] metric in self?.show(metric) }
    model.rows.sensorPointerY = { [weak self] in
      guard let self, self.model.current == .sensors else { return nil }
      #if DEBUG
        if Sweep.active { return Sweep.pointer?.y }
      #endif
      let point = NSEvent.mouseLocation
      return self.mainPanel.frame.contains(point) ? point.y : nil
    }
    model.distanceToFanPanel = { [weak self] in
      guard let self, self.side.isVisible else { return nil }
      let pointer = NSEvent.mouseLocation
      let frame = self.side.frame
      if frame.contains(pointer) { return 0 }
      guard self.mainPanel.frame.contains(pointer) else { return nil }
      return max(frame.minX - pointer.x, pointer.x - frame.maxX, 1)
    }
    local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
      if event.type != .keyDown { self?.outside.localMouseDown() }
      guard let self, self.mainPanel.isVisible, self.mainPanel.attachedSheet == nil,
        NSApp.modalWindow == nil
      else { return event }
      if event.type != .keyDown {
        if event.type == .leftMouseDown && event.window === self.side && self.model.hover == .fans { self.model.hold() }
        return event
      }
      if event.keyCode == 53 {
        if self.side.isVisible { self.model.setHover(nil, instant: true) } else { self.close() }
        return nil
      }
      if event.window === self.mainPanel || event.window === self.side,
        event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
        let digit = event.charactersIgnoringModifiers.flatMap(Int.init),
        Module.allCases.indices.contains(digit - 1)
      {
        let target = Module.allCases[digit - 1]
        if self.model.current != target || self.model.settings {
          self.open(target, settings: false)
        }
        return nil
      }
      return event
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    refresh()
    #if DEBUG
      let sweeping = testing && CommandLine.arguments.contains("--benchmark") && CommandLine.arguments.contains("--sweep")
    #else
      let sweeping = false
    #endif
    if !sweeping {
      updateTask = Task { [model, weak self] in await model.run { [weak self] in self?.refresh() } }
    }
    let pressure = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical], queue: .main)
    self.pressure = pressure
    pressure.setEventHandler { [weak self] in self?.trimViews() }
    pressure.activate()
    // Initialize SwiftUI with one small panel. Other panels prepare on pointer entry.
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(120))
      guard let self, !self.mainPanel.isVisible else { return }
      self.prepare(.memory)
    }
    #if DEBUG
      if CommandLine.arguments.contains("--panels") {
        testing = true
        Task {
          await PanelDriver(app: self).run()
          NSApp.terminate(nil)
        }
      }
    #endif
  }

  @objc private func sleeping() {
    model.fans.stop()
    Task { [model] in await model.pauseSampling() }
    close()
    trimViews()
  }

  private var waitingForFans = false
  private var quitConfirmed = false

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if quitConfirmed { return .terminateNow }
    guard !waitingForFans else { return .terminateCancel }
    let restore = model.fans.busy || model.fans.needsRecovery
    guard restore || model.hasUnsavedHistory else { return .terminateNow }
    waitingForFans = true
    Task { @MainActor in
      while restore {
        if await model.restoreFansBeforeQuit() { break }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not confirm system fan control"
        alert.informativeText = "Check cooling and any other fan controllers before quitting."
        alert.addButton(withTitle: "Retry")
        alert.addButton(withTitle: "Cancel Quit")
        if !model.updates.installing { alert.addButton(withTitle: "Quit Anyway") }
        let choice = alert.runModal()
        if choice == .alertFirstButtonReturn { continue }
        if choice != .alertThirdButtonReturn || model.updates.installing {
          model.fans.cancelQuit()
          waitingForFans = false
          return
        }
        break
      }
      if !restore { model.fans.prepareForQuit() }
      updateTask?.cancel()
      processTask?.cancel()
      await model.pauseSampling()
      if !(await model.flushHistory()) {
        let alert = NSAlert()
        alert.messageText = "Could not save the latest history"
        alert.informativeText = "The previous file has been preserved."
        alert.runModal()
      }
      quitConfirmed = true
      sender.terminate(nil)
    }
    // Keep the normal run loop available to main-actor XPC replies and timeouts.
    // Reissue termination only after readback or an explicit user override.
    return .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    #if DEBUG
      if testing && waitingForFans {
        precondition(!model.fans.busy && model.fans.profile == .system)
        print("quit restored fan session")
      }
    #endif
    outside.stop()
    eviction?.cancel()
    cancelPreparation()
    pressure?.cancel()
    model.flushOptions()
    updateTask?.cancel()
    model.fans.stop()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !buttons.isEmpty { open(.sensors, settings: true) }
    return true
  }

  private func refresh() {
    let next = StatusStrip(model)
    // Each native button delivers its own identity even for keyboard and accessibility actions.
    let enabled = Set(next.items.map(\.module))
    for key in Set(buttons.keys).subtracting(enabled) {
      guard let old = buttons.removeValue(forKey: key) else { continue }
      if activeButton === old.button { activeButton = nil }
      NSStatusBar.system.removeStatusItem(old)
    }
    for item in next.items.reversed() {
      let module = item.module
      let width = item.rect.width + 6
      let status: NSStatusItem
      let previous = strip?.items.first(where: { $0.module == module })
      if let existing = buttons[module] {
        status = existing
        if previous == item { continue }
      } else {
        status = NSStatusBar.system.statusItem(withLength: width)
        buttons[module] = status
        #if DEBUG
          if testing && CommandLine.arguments.contains("--idle") { status.isVisible = false }
        #endif
        if !testing { status.autosaveName = "ECR.\(module.rawValue)" }
        if let button = status.button {
          button.addTrackingArea(
            NSTrackingArea(
              rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
              owner: self, userInfo: ["module": module.rawValue]))
          button.target = self
          button.action = #selector(clicked(_:))
          button.sendAction(on: [.leftMouseDown, .rightMouseDown])
          button.imagePosition = .imageOnly
          button.imageScaling = .scaleNone
          button.setAccessibilityLabel("ECR · " + module.rawValue)
        }
      }
      if status.length != width { status.length = width }
      // A stale/live transition can change just the tooltip and VoiceOver value.
      if previous?.labels != item.labels || status.button?.image == nil {
        status.button?.image = next.image(for: item)
      }
      let summary = item.labels.joined(separator: " / ") + (item.lastKnown ? " (last known)" : "")
      status.button?.setAccessibilityValue(summary)
      status.button?.toolTip = "ECR · " + module.rawValue + " · " + summary
    }
    strip = next
  }

  private var hiddenModules: Set<Module> {
    Set(hosts.compactMap { module, host in host.window == nil || host.isHidden ? module : nil })
  }

  private func trimViews(expiredOnly: Bool = false) {
    if !expiredOnly { cancelPreparation() }
    let hidden = hiddenModules
    for module in expiredOnly ? hidden.intersection(expiry.expired(at: .now)) : hidden {
      hosts.removeValue(forKey: module)?.removeFromSuperview()
    }
    if !side.isVisible { side.clearDetail(discardShell: !expiredOnly || hosts.isEmpty) }
    scheduleEviction()
  }

  private func scheduleEviction() {
    // New deadlines are always 45 seconds away. An earlier wake can recheck
    // them without queuing another sleeping task on every open and close.
    guard let next = expiry.update(hidden: hiddenModules, at: .now),
      eviction == nil else { return }
    eviction = Task { [weak self] in
      do {
        try await Task.sleep(until: next, tolerance: .milliseconds(100), clock: .continuous)
      } catch { return }
      #if DEBUG
        if self?.holdingTestPanel == true {
          print("expiry wake lateness", next.duration(to: .now))
        }
      #endif
      guard !Task.isCancelled else { return }
      self?.eviction = nil
      self?.trimViews(expiredOnly: true)
    }
  }

  private func cancelPreparation() {
    preparation?.cancel()
    preparation = nil
    preparing = nil
  }

  private func prepare(_ module: Module) {
    guard buttons[module] != nil, hosts[module] == nil else { return }
    model.refreshPanel(module)
    let host = panelHost(module, settings: false)
    var size = Self.size(module, settings: false, hardware: model)
    if let screen = buttons[module]?.button?.window?.screen ?? NSScreen.main {
      size.height = min(size.height, screen.visibleFrame.height - 6)
    }
    host.frame = CGRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    scheduleEviction()
  }

  @objc private func mouseEntered(_ event: NSEvent) {
    guard let name = event.trackingArea?.userInfo?["module"] as? String,
      let module = Module(rawValue: name)
    else { return }
    #if DEBUG
      if holdingTestPanel { return }
    #endif
    requestPreparation(module)
  }

  private func requestPreparation(_ module: Module) {
    cancelPreparation()
    guard hosts[module] == nil else { return }
    preparing = module
    preparation = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
      guard let self, !Task.isCancelled, preparing == module else { return }
      preparation = nil
      preparing = nil
      prepare(module)
    }
  }

  @objc private func mouseExited(_ event: NSEvent) {
    guard let name = event.trackingArea?.userInfo?["module"] as? String,
      let module = Module(rawValue: name)
    else { return }
    leave(module)
  }

  private func leave(_ module: Module) {
    if preparing == module { cancelPreparation() }
  }

  @objc private func clicked(_ sender: NSStatusBarButton) {
    guard let module = buttons.first(where: { $0.value.button === sender })?.key else { return }
    activeButton = sender
    let event = NSApp.currentEvent
    let settings = event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true
    if mainPanel.isVisible && model.current == module && model.settings == settings {
      close()
      return
    }
    open(module, settings: settings)
  }

  static func size(_ module: Module, settings: Bool, hardware: Monitor? = nil) -> CGSize {
    if settings { return CGSize(width: 350, height: 620) }
    switch module {
    case .sensors:
      var height: CGFloat = 650
      if let hardware {
        if !hardware.snapshot.battery.present { height -= 96 }
        if !hardware.showsFanControl { height -= 27 }
        switch hardware.snapshot.fanCount {
        case 0: height -= 40
        case 1: height -= 15
        default: break
        }
      }
      return CGSize(width: 288, height: height)
    case .memory: return CGSize(width: 300, height: 565)
    case .network: return CGSize(width: 320, height: 576)
    }
  }
  private func panelHost(_ module: Module, settings: Bool) -> NSView {
    let cacheable = !settings
    let host: NSView
    if cacheable, let cached = hosts[module] {
      host = cached
    } else {
      let view = NSHostingView(
        rootView: PanelView(module: module, settings: settings).environment(model))
      view.sizingOptions = []
      view.safeAreaRegions = []
      host = view
      if cacheable { hosts[module] = host }
    }
    return host
  }
  private func open(_ module: Module, settings: Bool) {
    guard let button = buttons[module]?.button ?? activeButton ?? buttons.values.first?.button,
      let win = button.window,
      let screen = win.screen ?? NSScreen.main
    else { return }
    cancelPreparation()
    if let old = model.current { periods[old] = model.period }
    let period = periods[module] ?? .hour
    if model.period != period { model.period = period }
    model.setHover(nil, instant: true)
    model.current = module
    model.settings = settings
    if !settings { model.refreshPanel(module) }
    model.refreshPublicIP()
    let safe = screen.visibleFrame
    let frame = win.convertToScreen(button.convert(button.bounds, to: nil))
    // macOS can report an approximate window frame for a menu extra.
    // Placement can follow the pointer, but module selection always uses the sender.
    let pointer = NSEvent.mouseLocation
    let anchor = screen.frame.contains(pointer) && pointer.y >= safe.maxY ? pointer.x : frame.midX
    let size = Self.size(module, settings: settings, hardware: model)
    let height = min(size.height, safe.height - 6)
    let rect = CGRect(
      x: max(safe.minX + 3, min(safe.maxX - size.width - 3, round(anchor - size.width / 2))),
      y: safe.maxY - height - 2, width: size.width, height: height)
    processTask?.cancel()
    processTask = nil
    if !settings {
      if module == .memory { processTask = Task { [model] in await model.trackMemory() } }
      if module == .network {
        processTask = Task { [model] in
          // Avoid launching nettop for a panel crossed in a rapid switch.
          do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
          await model.trackNetwork()
        }
      }
    }
    let host = panelHost(module, settings: settings)
    // Keep cached modules attached. Only the visible module observes sample ticks.
    let container = primaryContainer
    if mainPanel.contentView !== container { mainPanel.contentView = container }
    for previous in container.subviews where previous !== host && !previous.isHidden {
      if hosts.values.contains(where: { $0 === previous }) {
        previous.isHidden = true
      } else {
        previous.removeFromSuperview()
      }
    }
    let resized = mainPanel.frame.size != rect.size
    if mainPanel.frame != rect { mainPanel.setFrame(rect, display: false) }
    if host.frame.size != rect.size { host.frame = CGRect(origin: .zero, size: rect.size) }
    if host.superview !== container {
      host.autoresizingMask = []
      container.addSubview(host)
    }
    host.isHidden = false
    if resized { mainPanel.invalidateShadow() }
    scheduleEviction()
    if !mainPanel.isVisible { mainPanel.orderFrontRegardless() }
    if !mainPanel.isKeyWindow { mainPanel.makeKey() }
    #if DEBUG
      if testing && CommandLine.arguments.contains("--benchmark") && !CommandLine.arguments.contains("--memory") { return }
    #endif
    outside.start { [weak self] in
      #if DEBUG
        if let self, self.holdingTestPanel {
          self.excludedClicks += 1
          return
        }
      #endif
      self?.close()
    }
  }
  private func close() {
    cancelPreparation()
    if let old = model.current { periods[old] = model.period }
    detailEviction?.cancel()
    processTask?.cancel()
    processTask = nil
    model.current = nil
    model.setHover(nil, instant: true)
    mainPanel.orderOut(nil)
    for view in primaryContainer.subviews { view.removeFromSuperview() }
    // Keep the empty masked container attached across visits. All hosts are detached above.
    side.clearDetail(discardShell: hosts.isEmpty)
    scheduleEviction()
    outside.stop()
  }

  private func show(_ metric: Metric?) {
    detailEviction?.cancel()
    guard let metric, let screen = mainPanel.screen, mainPanel.isVisible else {
      if side.isVisible { side.orderOut(nil) }
      if model.current == nil || model.settings {
        side.clearDetail()
      } else {
        detailEviction = Task { [weak self] in
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
          guard let self, !self.side.isVisible else { return }
          self.side.clearDetail()
        }
      }
      return
    }
    let safe = screen.visibleFrame
    let parent = mainPanel.frame
    let fan = metric == .fans
    let desired: CGFloat = fan ? FansView.panelSize.width : 600
    let left = parent.minX - safe.minX
    let right = safe.maxX - parent.maxX
    let onLeft = left >= desired || left >= right
    let width = min(desired, max(left, right))
    let height = min(fan ? (model.fans.single ? FansView.singlePanelSize.height : FansView.panelSize.height) : 500, safe.height - 6)
    #if DEBUG
      let mouse = Sweep.pointer ?? NSEvent.mouseLocation
    #else
      let mouse = NSEvent.mouseLocation
    #endif
    let top = fan ? parent.maxY - 28 : min(safe.maxY, mouse.y + 8)
    let frame = CGRect(
      x: onLeft ? parent.minX - width : parent.maxX, y: max(safe.minY + 2, round(top - height)),
      width: width, height: height)
    side.display(metric, model: model, at: frame)
  }
}

// Keep the environment and hosting root stable while the pointer crosses rows.
@MainActor @Observable private final class SideSelection {
  var metric: Metric
  var generation: UInt64

  init(_ metric: Metric, generation: UInt64) {
    self.metric = metric
    self.generation = generation
  }

  func update(_ metric: Metric, generation: UInt64) {
    self.metric = metric
    self.generation = generation
  }
}

private struct SideRoot: View {
  let model: Monitor
  let selection: SideSelection

  var body: some View {
    SideView(metric: selection.metric, generation: selection.generation).environment(model)
  }
}

struct SideView: View {
  @Environment(Monitor.self) private var model
  let metric: Metric
  var generation: UInt64? = nil
  var body: some View {
    Group {
      if metric == .fans {
        FansView()
      } else {
        DetailChart(metric: metric)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .foregroundStyle(.white.opacity(0.86))
    .modifier(PanelGlass())
    .onHover { inside in
      model.sideHover(metric, inside: inside, generation: generation)
    }
  }
}

#if DEBUG
  extension Application {
    // Keep the production window state private. The isolated runner exercises
    // the same actions and observes the same host lifetimes as normal dispatch.
    @MainActor struct PanelDriver {
      fileprivate let app: Application

      var model: Monitor { app.model }
      var mainPanel: Flyout { app.mainPanel }
      var side: Flyout { app.side }
      var buttons: [Module: NSStatusItem] { app.buttons }
      var hosts: [Module: NSView] { app.hosts }
      var processTask: Task<Void, Never>? { app.processTask }
      var outsideRegistrations: Int { app.outside.registrations }
      var hasOutsideMonitor: Bool { app.outside.active }
      func holdForExpiry(_ active: Bool) {
        precondition(testing)
        app.holdingTestPanel = active
        if !active { print("expiry excluded clicks", app.excludedClicks) }
      }
      var testing: Bool { app.testing }

      func open(_ module: Module, settings: Bool) { app.open(module, settings: settings) }
      func close() { app.close() }
      func trimViews() { app.trimViews() }
      func prepare(_ module: Module) { app.prepare(module) }
      func requestPreparation(_ module: Module) { app.requestPreparation(module) }
      func leave(_ module: Module) { app.leave(module) }
      var pendingPreparation: Task<Void, Never>? { app.preparation }
      func refresh() { app.refresh() }
    }
  }
#endif
