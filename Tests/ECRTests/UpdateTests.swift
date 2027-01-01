import Foundation
import Testing
@testable import ECR

@Test @MainActor func updateConsent() {
  let updates = Monitor(isolated: true).updates
  #expect(!updates.automatic)
  #expect(!updates.notifications)
  #expect(!updates.downloads)
  #expect(!Updates.shouldNotify(enabled: false, build: "29", previous: nil))
  #expect(!Updates.shouldNotify(enabled: true, build: "29", previous: "29"))
  #expect(Updates.shouldNotify(enabled: true, build: "30", previous: "29"))
}

@Test @MainActor func updateDelegates() {
  let updates = Updates()
  for selector in [
    "updater:shouldProceedWithUpdate:updateCheck:error:",
    "updater:willInstallUpdateOnQuit:immediateInstallationBlock:",
    "updater:willInstallUpdate:", "updater:didFinishUpdateCycleForUpdateCheck:error:",
    "standardUserDriverWillHandleShowingUpdate:forUpdate:state:",
    "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"
  ] {
    #expect(updates.responds(to: NSSelectorFromString(selector)), "Missing \(selector)")
  }
}
