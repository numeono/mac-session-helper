// This fixture has no helper, socket, Keychain or permissions. It exercises
// the production launch code with a current-version, loopback-only feed.
import AppKit
import Sparkle

@main @MainActor final class Startup: NSObject, NSApplicationDelegate {
    let updates = Updates {
        UpdatePolicy(activeTasks: 0, ownsUnlock: false, unlocking: false, configuring: false, eligible: true)
    }
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = Startup()
        app.delegate = delegate
        app.run()
    }
    func applicationDidFinishLaunching(_ note: Notification) {
        for selector in ["updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:",
                         "updaterWillRelaunchApplication:", "updater:didAbortWithError:",
                         "updater:shouldDownloadReleaseNotesForUpdate:"] {
            guard updates.responds(to: NSSelectorFromString(selector)) else {
                print("Missing delegate \(selector)")
                exit(3)
            }
        }
        updates.start()
        updates.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
    }
}
