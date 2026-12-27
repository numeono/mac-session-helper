import AppKit
#if SIGNED_UPDATES
import Sparkle
#endif

// The local, unsigned-for-distribution build has no network dependency.
// Only the coordinator links Sparkle in a signed release. The AutoFill app
// has no update feed, framework or installation API.
@MainActor final class Updates: NSObject {
    let gate = RestartGate()
    private let currentPolicy: () -> UpdatePolicy
    private var started = false
    #if SIGNED_UPDATES
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    var channel: String { "GitHub updates" }
    #else
    var channel: String { "local build, updates off" }
    #endif

    init(currentPolicy: @escaping () -> UpdatePolicy) {
        self.currentPolicy = currentPolicy
    }

    func start() {
        guard !started else { return }
        started = true
        #if SIGNED_UPDATES
        controller.startUpdater()
        if controller.updater.automaticallyChecksForUpdates {
            controller.updater.checkForUpdatesInBackground()
        }
        #endif
    }

    func check() {
        guard started, !gate.restarting else { return }
        #if SIGNED_UPDATES
        controller.checkForUpdates(nil)
        #else
        HelperDialog("Updates are off",
            detail: "This local build has no GitHub feed. Signed releases check for updates when the helper starts.").show()
        #endif
    }

    func poll() {
        if gate.waiting { gate.retry(currentPolicy()) }
    }
}

#if SIGNED_UPDATES
extension Updates: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        gate.postpone(ifUnsafe: currentPolicy(), resume: installHandler)
    }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        gate.reset()
    }
    // Sparkle can skip the postponement callback for a previously deferred
    // update. Recheck again in applicationShouldTerminate on this path.
    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        gate.markRelaunch()
    }
    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate item: SUAppcastItem) -> Bool {
        false
    }
}
#endif
