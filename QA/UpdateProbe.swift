import AppKit
import Sparkle

@main @MainActor final class UpdateProbe: NSObject, SPUUpdaterDelegate {
  static func main() throws {
    let app = NSApplication.shared
    let delegate = UpdateProbe()
    let controller = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: nil)
    try controller.updater.start()
    precondition(!controller.updater.automaticallyChecksForUpdates)
    precondition(!controller.updater.automaticallyDownloadsUpdates)
    controller.updater.checkForUpdateInformation()
    withExtendedLifetime((controller, delegate)) { app.run() }
  }

  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    print("Received", item.displayVersionString)
    exit(item.propertiesDictionary["ecrTeam"] as? String == "TEST123456" ? 0 : 2)
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    print(error)
    exit(3)
  }
}
