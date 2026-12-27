import AppKit

@MainActor final class AutoFillController {
    private let pair: Companion
    init(pair: Companion = .installed) { self.pair = pair }

    private var opening = false
    private var showAfterLaunch = false
    private var stopping = false

    var conflict: Bool { pair.conflictingChild }

    var setupOpen: Bool {
        opening || NSRunningApplication.runningApplications(withBundleIdentifier: pair.childID).contains {
            $0.bundleURL?.path == pair.child.path && $0.activationPolicy == .regular && !$0.isTerminated
        }
    }

    // Always address the signed nested app by its canonical path. No bundle
    // search, distributed notifications, arbitrary arguments or credential IPC.
    func open(settings: Bool) {
        guard !stopping else { return }
        if opening {
            showAfterLaunch = showAfterLaunch || settings
            return
        }
        guard !conflict, Bundle.main.bundleURL.path == pair.parent.path, pair.isValid,
              pair.matches(.current, url: pair.parent, id: pair.parentID) else {
            if settings { showError() }
            return
        }
        opening = true
        if !settings {
            // A child is bound to the specific process that launched it. During
            // a rapid restart LaunchServices may otherwise reuse a dying child.
            // Wait only during startup. Never restart a deliberately quit app.
            waitForPreviousChild(until: .now + .seconds(25))
        } else {
            launch(settings: true)
        }
    }

    private func waitForPreviousChild(until deadline: ContinuousClock.Instant) {
        guard !stopping else { return }
        let previous = NSRunningApplication.runningApplications(withBundleIdentifier: pair.childID)
            .contains { !$0.isTerminated && $0.bundleURL?.path == pair.child.path }
        if previous && ContinuousClock.now < deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.waitForPreviousChild(until: deadline)
            }
            return
        }
        let settings = showAfterLaunch
        showAfterLaunch = false
        guard !previous, !conflict, pair.isValid, pair.matches(.current, url: pair.parent, id: pair.parentID) else {
            opening = false
            if settings { showError() }
            return
        }
        launch(settings: settings)
    }

    private func launch(settings: Bool) {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = settings
        options.addsToRecentItems = false
        options.promptsUserIfNeeded = settings
        if !settings { options.arguments = ["--background"] }
        NSWorkspace.shared.openApplication(at: pair.child, configuration: options) { [weak self] app, error in
            DispatchQueue.main.async {
                guard let self, !self.stopping else { return }
                self.opening = false
                if self.showAfterLaunch {
                    self.showAfterLaunch = false
                    self.open(settings: true)
                } else if settings {
                    guard error == nil, let app,
                          self.pair.matches(app, url: self.pair.child, id: self.pair.childID) else {
                        self.showError()
                        return
                    }
                }
            }
        }
    }

    private func showError() {
        let detail = conflict
            ? "Quit the separate Sensitive Fields AutoFill app, then open AutoFill settings again."
            : "Check the installed Mac Session Helper bundle and its embedded AutoFill app."
        HelperDialog("AutoFill couldn’t start", detail: detail).show()
    }

    func stop() {
        stopping = true
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: pair.childID)
        where pair.matches(app, url: pair.child, id: pair.childID) {
            app.terminate()
        }
    }
}
