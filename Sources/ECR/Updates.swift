import Sparkle
import SwiftUI
import UserNotifications

@MainActor @Observable final class Updates: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate,
  UNUserNotificationCenterDelegate {
  @ObservationIgnored private var controller: SPUStandardUpdaterController?
  var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  private(set) var available: String?
  private(set) var installing = false
  private(set) var automatic = false
  private(set) var downloads = false
  private(set) var notifications = false
  private(set) var lastCheck: Date?
  private(set) var error: String?
  private static let reminder = "ECRUpdate"

  func start() {
    guard Bundle.main.bundleIdentifier == "local.zlatych.ECR" else { return }
    let driver = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    controller = driver
    UNUserNotificationCenter.current().delegate = self
    notifications = UserDefaults.standard.bool(forKey: "UpdateNotifications")
    do {
      try driver.updater.start()
      syncSettings()
    } catch {
      self.error = error.localizedDescription
      controller = nil
    }
  }

  private func syncSettings() {
    guard let updater = controller?.updater else { return }
    automatic = updater.automaticallyChecksForUpdates
    downloads = updater.automaticallyDownloadsUpdates
    lastCheck = updater.lastUpdateCheckDate
  }

  func setAutomatic(_ enabled: Bool) {
    guard let updater = controller?.updater else { return }
    if !enabled {
      updater.automaticallyDownloadsUpdates = false
      setNotifications(false)
    }
    updater.automaticallyChecksForUpdates = enabled
    syncSettings()
  }

  func setDownloads(_ enabled: Bool) {
    guard automatic else { return }
    controller?.updater.automaticallyDownloadsUpdates = enabled
    syncSettings()
  }

  func setNotifications(_ enabled: Bool) {
    guard controller != nil else { return }
    error = nil
    notifications = enabled
    if !enabled {
      UserDefaults.standard.set(false, forKey: "UpdateNotifications")
      clearReminder()
      return
    }
    Task {
      let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
      guard notifications && automatic else { return }
      notifications = allowed == true
      UserDefaults.standard.set(notifications, forKey: "UpdateNotifications")
      if !notifications { error = "Allow notifications in System Settings." }
    }
  }

  func check() {
    guard let controller, controller.updater.canCheckForUpdates else {
      error = "Update check unavailable. Try again later."
      return
    }
    error = nil
    NSApp.activate()
    controller.checkForUpdates(nil)
  }

  var supportsGentleScheduledUpdateReminders: Bool { true }

  func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { false }

  func standardUserDriverWillHandleShowingUpdate(
    _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    syncSettings()
    available = update.displayVersionString
    if !state.userInitiated { remind(update) }
  }

  static func shouldNotify(enabled: Bool, build: String, previous: String?) -> Bool {
    enabled && previous != build
  }

  private func remind(_ item: SUAppcastItem) {
    let defaults = UserDefaults.standard
    let build = item.versionString
    guard Self.shouldNotify(enabled: automatic && notifications, build: build,
      previous: defaults.string(forKey: "LastUpdateNotification")) else { return }
    let content = UNMutableNotificationContent()
    content.title = "Engine Control Room \(item.displayVersionString) is available"
    content.body = "Click to review the update."
    let request = UNNotificationRequest(identifier: Self.reminder, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { error in
      if error == nil { UserDefaults.standard.set(build, forKey: "LastUpdateNotification") }
    }
  }

  private func clearReminder() {
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.reminder])
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier { await check() }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .list] }

  func standardUserDriverWillFinishUpdateSession() {
    if !installing { available = nil }
    clearReminder()
    syncSettings()
  }

  func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
    updateCheck: SPUUpdateCheck) throws {
    let team = Bundle.main.object(forInfoDictionaryKey: "ECRSigningTeam") as? String
    guard let team, item.propertiesDictionary["ecrTeam"] as? String == team else {
      throw NSError(domain: "ECRUpdates", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "This release uses a different signing team. Update manually to protect fan service access."
      ])
    }
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    installing = false
    available = nil
  }

  func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
    installing = true
  }

  func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
    immediateInstallationBlock: @escaping () -> Void) -> Bool {
    installing = true
    available = item.displayVersionString
    remind(item)
    return false
  }

  func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
    error: Error?) {
    syncSettings()
  }
}

struct UpdatePreferences: View {
  @Environment(Monitor.self) private var model
  let updates: Updates

  var body: some View {
    HStack {
      Text("Updates").font(.headline)
      if let version = updates.version { Text(version).foregroundStyle(.secondary) }
      Spacer()
      Button(updates.available.map { "Review \($0)…" } ?? "Check for Updates…") {
        updates.check()
        if updates.error == nil { model.dismiss?() }
      }.buttonStyle(PanelActionStyle())
    }
    Toggle("Check GitHub daily", isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic))
    Toggle("Notify me about new versions", isOn: Binding(
      get: { updates.notifications }, set: updates.setNotifications)).disabled(!updates.automatic)
    Toggle("Download and install on quit", isOn: Binding(
      get: { updates.downloads }, set: updates.setDownloads)).disabled(!updates.automatic)
    if let error = updates.error {
      Text(error).font(.caption).foregroundStyle(.orange)
    } else if let date = updates.lastCheck {
      Text("Last checked \(date.formatted())").font(.caption).foregroundStyle(.secondary)
    }
  }
}
