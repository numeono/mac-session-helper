import AppKit
import ApplicationServices
import CoreGraphics
import Security
import OpenDirectory
import Darwin

let appID = Companion.installed.parentID
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
let fm = FileManager.default
let base = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MacSessionHelper")
let socketPath = base.appendingPathComponent("control.sock").path
let configURL = base.appendingPathComponent("config.json")
let recoveryURL = base.appendingPathComponent("relock.json")
let failureURL = base.appendingPathComponent("unlock-blocked")

// Treat unreadable paths and broken symlinks as blocked. Only ENOENT
// proves absence. An unverified previous attempt must never be retried.
func attemptBlocked() -> Bool { StateFiles.hasMarker(failureURL) }

func secureDirectory() throws {
    if !fm.fileExists(atPath: base.path) {
        try fm.createDirectory(at: base, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
    }
    var st = stat()
    guard lstat(base.path, &st) == 0, st.st_uid == getuid(),
          (st.st_mode & S_IFMT) == S_IFDIR, (st.st_mode & 0o077) == 0 else {
        throw SessionError.unsafeSession
    }
}

func writeJSON(_ object: [String: Any], to url: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    try data.write(to: url, options: .atomic)
}
// The screen-unlock process never opens an AutoFill service. The account
// reference identifies this feature in the current user's local Keychain.
private let unlockVault = Vault(service: Vault.unlockService)
private let unlockRef = UUID(uuidString: "D5BFE6F0-CAEE-4EF2-AA88-55D217C306CB")!

func passwordData() throws -> Data {
    do { return try unlockVault.readData(unlockRef) }
    catch { throw SessionError.credential }
}

func hasCredential() -> Bool { (try? unlockVault.isEnrolled(unlockRef)) == true }

func savePassword(_ password: String) throws {
    do { try unlockVault.saveUnlock(password, ref: unlockRef) }
    catch { throw SessionError.credential }
}

func lockScreen() -> Bool {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW) else { return false }
    defer { dlclose(handle) }
    guard let sym = dlsym(handle, "SACLockScreenImmediate") else { return false }
    typealias LockFunction = @convention(c) () -> Int32
    return unsafeBitCast(sym, to: LockFunction.self)() == 0
}

func attribute(_ element: AXUIElement, _ key: CFString) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key, &value) == .success else { return nil }
    return value
}

// Diagnostic metadata only. Never read AXValue, field text, or account names.
func focusDiagnostic() -> [String: Any] {
    let root = AXUIElementCreateSystemWide()
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &value)
    var info: [String: Any] = ["focused_element_result": result.rawValue]
    if let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
        let field = unsafeBitCast(value, to: AXUIElement.self)
        var pid: pid_t = 0
        info["pid_result"] = AXUIElementGetPid(field, &pid).rawValue
        info["bundle"] = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "unavailable"
        info["role"] = attribute(field, kAXRoleAttribute as CFString) as? String ?? "unavailable"
        info["subrole"] = attribute(field, kAXSubroleAttribute as CFString) as? String ?? "unavailable"
    }
    return info
}

func focusedLoginField() -> AXUIElement? {
    guard AXIsProcessTrusted(),
          let focus = attribute(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString),
          CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
    let field = unsafeBitCast(focus, to: AXUIElement.self)
    var pid: pid_t = 0
    guard AXUIElementGetPid(field, &pid) == .success,
          isTrustedLoginwindow(pid: pid),
          attribute(field, kAXRoleAttribute as CFString) as? String == kAXTextFieldRole,
          attribute(field, kAXSubroleAttribute as CFString) as? String == kAXSecureTextFieldSubrole,
          attribute(field, kAXEnabledAttribute as CFString) as? Bool == true else { return nil }
    return field
}

// Focus only one unambiguous secure field belonging to Apple's loginwindow.
// Never inspect AXValue or infer a password target from screen coordinates.
func focusLoginPasswordField() -> Bool {
    guard session()?.locked == true else { return false }
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow")
    guard apps.count == 1, let app = apps.first,
          isTrustedLoginwindow(pid: app.processIdentifier) else { return false }
    var queue = [AXUIElementCreateApplication(app.processIdentifier)]
    var visited: [AXUIElement] = []
    var candidates: [AXUIElement] = []
    let deadline = ProcessInfo.processInfo.systemUptime + 2
    while !queue.isEmpty && visited.count < 256 {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
        let element = queue.removeFirst()
        if visited.contains(where: { CFEqual($0, element) }) { continue }
        visited.append(element)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == app.processIdentifier else { continue }
        let role = attribute(element, kAXRoleAttribute as CFString) as? String
        let subrole = attribute(element, kAXSubroleAttribute as CFString) as? String
        if role == (kAXTextFieldRole as String), subrole == (kAXSecureTextFieldSubrole as String),
           (attribute(element, kAXEnabledAttribute as CFString) as? Bool) == true {
            candidates.append(element)
        }
        if let children = attribute(element, kAXChildrenAttribute as CFString) as? [AXUIElement] {
            guard children.count + queue.count + visited.count <= 256 else { return false }
            queue.append(contentsOf: children)
        }
    }
    guard queue.isEmpty, candidates.count == 1, session()?.locked == true else { return false }
    return AXUIElementSetAttributeValue(candidates[0], kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
}

func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        waitForSystemUpdates(0.05)
    }
}

@MainActor final class Helper: NSObject, NSApplicationDelegate {
    var book = LeaseBook()
    var identity = ""
    var timer: Timer?
    var menuItem: NSStatusItem?
    var enabled = false
    var configuring = false
    var lastError: String? = nil
    var listener: Int32 = -1
    var idleLockEnabled = false
    var lastTaskActivity: Double = 0
    private let autoFill = AutoFillController()
    private lazy var updates = Updates { [unowned self] in self.updatePolicy }
    private var updatePolicy: UpdatePolicy {
        UpdatePolicy(activeTasks: book.leases.count, ownsUnlock: book.ownsUnlock || book.lockPending, unlocking: unlockInProgress,
                     configuring: configuring || autoFill.setupOpen, eligible: eligible())
    }
    private lazy var overview: Overview = {
        let view = Overview()
        view.unlock.target = self
        view.unlock.action = #selector(setup)
        view.autoFill.target = self
        view.autoFill.action = #selector(showAutoFill)
        view.refresh.target = self
        view.refresh.action = #selector(showStatus)
        return view
    }()
    var unlockInProgress = false
    var cancelUnlock = false

    func eligible() -> Bool { session()?.eligible(uid: getuid(), identity: identity) == true }
    private let clock = TaskClock()
    var now: Double { clock.seconds() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard getuid() != 0, geteuid() == getuid(), Vault.disablePrompts(),
              let s = session(), s.loginDone, s.uid == getuid(), !s.identity.isEmpty else { exit(3) }
        guard Bundle.main.bundleURL.path == Companion.installed.parent.path,
              Companion.installed.isValid,
              Companion.installed.matches(.current, url: Companion.installed.parent, id: appID) else { exit(6) }
        identity = s.identity
        lastTaskActivity = now
        // Bound each Accessibility IPC call so stale targets cannot freeze
        // the command handler and its relock timer indefinitely.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        do { try secureDirectory() } catch { exit(4) }
        let config = StateFiles.readJSON(configURL)
        enabled = config["enabled"] as? Bool == true
        idleLockEnabled = config["idleLock"] as? Bool == true
        // Never restore leases or unlock at launch. A restart can only relock a
        // desktop this helper previously unlocked in THIS login session.
        let recovery = StateFiles.readJSON(recoveryURL)
        if recovery["session"] as? String == identity {
            book.ownsUnlock = true
            try? relock()
        } else { try? StateFiles.removeMarker(recoveryURL) }
        buildMenu()
        do { try startServer() } catch { exit(5) }
        let watchdog = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = watchdog
        for mode in [RunLoop.Mode.default, .modalPanel, .eventTracking] {
            RunLoop.main.add(watchdog, forMode: mode)
        }
        autoFill.open(settings: false)
        updates.start()
        // A logout terminates this Aqua LaunchAgent. No system daemon is installed.
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !configuring, !unlockInProgress, !updates.gate.restarting else { return true }
        showStatus()
        #if SIGNED_UPDATES
        updates.check()
        #endif
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Sparkle must never interrupt an unlock, active task or pending relock.
        if (updates.gate.restarting || updates.gate.waiting) && !updatePolicy.canRestart {
            updates.gate.reset()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Best effort on normal exit. The same-session recovery marker
        // stays on disk if macOS refuses the lock or the process is killed.
        if (book.ownsUnlock || book.lockPending) && eligible() { try? relock() }
        autoFill.stop()
    }

    func buildMenu() {
        menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menuItem?.button?.image = SessionMark.menuImage()
        let menu = NSMenu()
        func add(_ title: String, _ icon: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            item.target = self
        }
        add("Mac Session Helper…", "macwindow", #selector(showStatus))
        menu.addItem(.separator())
        add("Screen unlocking…", "lock.display", #selector(setup))
        add("Password AutoFill…", "ellipsis.rectangle", #selector(showAutoFill))
        menu.addItem(.separator())
        add("Pause unlocking and lock", "pause.circle", #selector(pauseFromMenu))
        add("Resume unlocking", "play.circle", #selector(resumeFromMenu))
        add("Forget unlock password…", "trash", #selector(forgetUnlock))
        add("Lock now", "lock", #selector(lockFromMenu))
        menu.addItem(.separator())
        add("Check for Updates…", "arrow.triangle.2.circlepath", #selector(checkUpdates))
        menuItem?.menu = menu
    }

    @objc func checkUpdates() {
        guard !configuring, !unlockInProgress, session()?.locked == false, !autoFill.setupOpen else { return }
        updates.check()
    }

    @objc func showAutoFill() {
        guard eligible(), !configuring, !unlockInProgress, session()?.locked == false,
              !updates.gate.restarting else { return }
        autoFill.open(settings: true)
    }

    @objc func showStatus() {
        guard !unlockInProgress, !configuring, !updates.gate.restarting else { return }
        overview.update(enabled: enabled, blocked: attemptBlocked(),
                        trusted: AXIsProcessTrusted(), credential: hasCredential(),
                        locked: session()?.locked, tasks: book.leases.count, conflict: autoFill.conflict,
                        build: "Version \(appVersion) (\(updates.channel))")
        NSApp.activate(ignoringOtherApps: true)
        overview.window.makeKeyAndOrderFront(nil)
    }
    func persistConfig() throws {
        try writeJSON(["enabled": enabled, "idleLock": idleLockEnabled, "idleSeconds": 900], to: configURL)
    }
    func markOwned() throws {
        try writeJSON(["session": identity], to: recoveryURL)
        book.ownsUnlock = true
    }
    func relock() throws {
        book.requestLock()
        guard eligible() else { throw SessionError.unsafeSession }
        if session()?.locked != true {
            guard lockScreen() else { throw SessionError.lockFailed }
            for _ in 0..<30 {
                if session()?.locked == true { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        guard let result = session(), result.eligible(uid: getuid(), identity: identity), result.locked
        else { throw SessionError.lockFailed }
        book.clear()
        try? StateFiles.removeMarker(recoveryURL)
    }
    func tick() {
        guard eligible(), !unlockInProgress else { return }
        defer { updates.poll() }
        book.expire(now: now)
        if session()?.locked == true {
            // External/manual locking revokes every existing lease. A renewal
            // can never unlock it again.
            book.clear()
            try? StateFiles.removeMarker(recoveryURL)
        } else if book.shouldRelock || (idleLockEnabled && now - lastTaskActivity >= 900 &&
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!) >= 900) {
            if configuring {
                NSApp.abortModal()
                NSApp.modalWindow?.orderOut(nil)
            }
            do { try relock(); lastError = nil } catch { lastError = message(error) }
        }
    }
    func recordUnlock(stage: String, elapsed: Double, samples: Int) {
        // Bounded diagnostic snapshot: no field values, account names or credentials.
        try? writeJSON(["time": ISO8601DateFormatter().string(from: Date()),
                        "stage": stage, "elapsed_seconds": elapsed, "focus_samples": samples,
                        "focus": focusDiagnostic(), "display_awake": displayIsAwake(),
                        "locked": session()?.locked as Any? ?? NSNull()],
                       to: base.appendingPathComponent("last-unlock.json"))
    }
    func unlock() throws {
        guard !unlockInProgress else { throw SessionError.invalidRequest }
        unlockInProgress = true
        cancelUnlock = false
        defer { unlockInProgress = false }
        guard eligible() else { throw SessionError.unsafeSession }
        guard enabled else { throw SessionError.disabled }
        guard !attemptBlocked() else { throw SessionError.unlockFailed }
        guard AXIsProcessTrusted() else { throw SessionError.accessibility }
        guard session()?.locked == true else { return }
        // Wake transitions can take several seconds. Wait for a stable secure
        // loginwindow field, never relaxing the target or session checks.
        let started = now
        guard wakeDisplay(eligible: { self.eligible() && self.enabled && !self.cancelUnlock }, report: { details in
            try? writeJSON(details, to: base.appendingPathComponent("last-wake.json"))
        }) else {
            recordUnlock(stage: "display_wake_timeout", elapsed: now - started, samples: 0)
            throw SessionError.displayWake
        }
        let focusStarted = now
        var focus = StableFocus()
        var candidate: AXUIElement?
        var dismissedSaver = false
        var requestedFocus = false
        var samples = 0
        key(0x38) // Shift: wake without entering text.
        while true {
            guard eligible(), enabled, !cancelUnlock else { throw SessionError.unsafeSession }
            // The owner (or native grace period) may unlock during the wake.
            if session()?.locked == false {
                recordUnlock(stage: "unlocked_during_wake", elapsed: now - started, samples: samples)
                return
            }
            let current = displayIsAwake() ? focusedLoginField() : nil
            let focused = current != nil
            if let current, let candidate, !CFEqual(current, candidate) { focus = StableFocus() }
            candidate = current
            samples += 1
            if focus.observe(focused, at: now) { break }
            if now - focusStarted >= 8 {
                recordUnlock(stage: "secure_focus_timeout", elapsed: now - started, samples: samples)
                throw SessionError.inputTarget
            }
            if !focused && !dismissedSaver && now - focusStarted >= 2 {
                key(0x35) // Escape, only while no secure field is focused.
                dismissedSaver = true
            }
            if !focused && !requestedFocus && now - focusStarted >= 3 {
                requestedFocus = true
                if eligible(), session()?.locked == true { _ = focusLoginPasswordField() }
            }
            waitForSystemUpdates(0.1)
        }
        guard let target = candidate, eligible(), enabled, !cancelUnlock, session()?.locked == true,
              displayIsAwake(), let current = focusedLoginField(), CFEqual(current, target) else {
            throw SessionError.inputTarget
        }
        recordUnlock(stage: "secure_focus_verified", elapsed: now - started, samples: samples)
        // Retrieve the credential only after the input target is verified.
        var bytes = try passwordData()
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        guard let string = String(data: bytes, encoding: .utf8) else { throw SessionError.credential }
        var chars = Array(string.utf16)
        defer { _ = chars.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        guard chars.count <= 1024 else { throw SessionError.credential }
        try markOwned()
        // Persist before typing. A failed attempt or crash must not create a
        // password retry loop. Only local setup clears this latch.
        try Data("Unlock attempt needs verification\n".utf8).write(to: failureURL, options: .atomic)
        var attemptCompleted = false
        var stage = "before_field_clear"
        defer {
            if !attemptCompleted {
                recordUnlock(stage: stage, elapsed: now - started, samples: samples)
            }
        }
        func requireSecureFocus() throws {
            guard now - started < 40 else { throw SessionError.interruptedInput }
            let deadline = now + 2
            var stable = StableFocus()
            while now < deadline {
                guard eligible(), enabled, !cancelUnlock, session()?.locked == true, displayIsAwake() else { throw SessionError.interruptedInput }
                // Once input starts a different secure field is not a valid
                // continuation, even if it is also hosted by loginwindow.
                guard let current = focusedLoginField(), CFEqual(current, target)
                else { throw SessionError.interruptedInput }
                if stable.observe(true, at: now) { return }
                waitForSystemUpdates(0.05)
            }
            throw SessionError.interruptedInput
        }
        try requireSecureFocus()
        key(0, flags: .maskCommand) // Select any existing password-field content.
        stage = "after_select_all"
        try requireSecureFocus()
        key(0x33) // Delete
        stage = "after_field_clear"
        try requireSecureFocus()
        for offset in stride(from: 0, to: chars.count, by: 20) {
            try requireSecureFocus()
            stage = "password_input_started"
            let count = min(20, chars.count - offset)
            let source = CGEventSource(stateID: .hidSystemState)
            let event = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: true)
            event?.flags = [] // Never inherit Command/Shift from earlier events.
            chars.withUnsafeBufferPointer { buffer in
                event?.keyboardSetUnicodeString(stringLength: count, unicodeString: buffer.baseAddress! + offset)
            }
            event?.post(tap: .cghidEventTap)
            waitForSystemUpdates(0.05)
            let release = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: false)
            release?.flags = []
            release?.post(tap: .cghidEventTap)
            waitForSystemUpdates(0.1)
        }
        stage = "before_submit"
        try requireSecureFocus()
        key(0x24) // Return
        stage = "awaiting_unlock"
        for _ in 0..<150 {
            waitForSystemUpdates(0.1)
            guard enabled, !cancelUnlock else { throw SessionError.interruptedInput }
            if eligible(), session()?.locked == false {
                try? StateFiles.removeMarker(failureURL)
                recordUnlock(stage: "unlock_verified", elapsed: now - started, samples: samples)
                attemptCompleted = true
                return
            }
        }
        throw SessionError.unlockFailed
    }

    @objc func setup() {
        guard eligible(), session()?.locked == false, !configuring, !unlockInProgress,
              !updates.gate.restarting, !book.lockPending else { return }
        configuring = true
        defer { configuring = false }
        guard var password = HelperDialog.screenUnlock().requestPassword() else { return }
        defer { password = "" }
        guard !password.isEmpty else { return }
        var setupStage = "reading the local account"
        do {
            guard eligible(), session()?.locked == false, !book.lockPending else { throw SessionError.unsafeSession }
            guard password.utf16.count <= 1024 else { throw SessionError.invalidRequest }
            let node = try ODNode(session: ODSession.default(), type: UInt32(kODNodeTypeLocalNodes))
            let record = try node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
            setupStage = "verifying the Mac password"
            try record.verifyPassword(password)
            setupStage = "saving the password in Keychain"
            guard eligible(), session()?.locked == false, !book.lockPending else { throw SessionError.unsafeSession }
            try savePassword(password)
            password = ""
            enabled = true
            idleLockEnabled = true
            setupStage = "saving helper settings"
            do {
                try persistConfig()
                if attemptBlocked() { try StateFiles.removeMarker(failureURL) }
            } catch {
                enabled = false
                try? persistConfig()
                throw SessionError.settings
            }
            lastError = nil
            try? writeJSON(["time": ISO8601DateFormatter().string(from: Date()), "ok": true],
                           to: base.appendingPathComponent("last-setup.json"))
            let detail = AXIsProcessTrusted()
                ? "Screen unlocking is enabled for desktop tasks on this Mac."
                : "Allow Mac Session Helper in System Settings under Privacy & Security → Device Control and Data Access."
            HelperDialog("Mac password saved", detail: detail).show()
        } catch {
            password = ""
            let e = error as NSError
            // Domain/code only. Never persist localized descriptions or userInfo,
            // which can contain account details. Never persist password input.
            lastError = "Setup failed while \(setupStage). Error \(e.domain) \(e.code)."
            try? writeJSON(["time": ISO8601DateFormatter().string(from: Date()), "ok": false,
                            "stage": setupStage, "domain": e.domain, "code": e.code],
                           to: base.appendingPathComponent("last-setup.json"))
            let guidance: String
            switch setupStage {
            case "verifying the Mac password":
                guidance = "Check your current Mac login password and try again."
            case "saving the password in Keychain":
                guidance = "Check that your login Keychain is unlocked, then try saving again."
            default:
                guidance = "Setup stopped while \(setupStage). Reopen Screen unlocking and try again."
            }
            HelperDialog("Couldn’t finish setup", detail: guidance).show()
        }
    }
    @objc func forgetUnlock() {
        guard eligible(), session()?.locked == false, !configuring, !unlockInProgress,
              !updates.gate.restarting else { return }
        configuring = true
        defer { configuring = false }
        guard book.leases.isEmpty, !book.ownsUnlock, !book.lockPending else {
            HelperDialog("Desktop in use", detail: "Finish active desktop tasks before removing the unlock password.").show()
            return
        }
        guard hasCredential() else {
            HelperDialog("No unlock password available", detail: "This build has no verified screen unlock item. Check Keychain Access for older installations.").show()
            return
        }
        guard HelperDialog.forgetUnlock().show(), eligible(), session()?.locked == false else { return }
        enabled = false
        do {
            try persistConfig()
            try unlockVault.delete(unlockRef)
            lastError = nil
            HelperDialog("Unlock password removed", detail: "Screen unlocking is off. AutoFill settings are unchanged.").show()
        } catch {
            lastError = "Could not finish removing the unlock password."
            HelperDialog("Check your local settings", detail: "Removal failed. Check the unlock password in Keychain Access and verify that unlocking is off.").show()
        }
    }

    @objc func pauseFromMenu() { _ = handle(["command": "pause"]) }
    @objc func resumeFromMenu() {
        guard eligible(), !configuring, !unlockInProgress, session()?.locked == false, hasCredential(), !attemptBlocked() else { return }
        guard !book.lockPending else { return }
        enabled = true
        do { try persistConfig() } catch {
            enabled = false
            lastError = SessionError.settings.rawValue
        }
    }
    @objc func lockFromMenu() { _ = handle(["command": "lock"]) }

    func status() -> [String: Any] {
        let s = session()
        let isEligible = s?.eligible(uid: getuid(), identity: identity) == true
        return ["ok": true, "version": appVersion, "eligible_session": isEligible,
                "locked": s?.locked as Any? ?? NSNull(), "enabled": enabled,
                "credential_saved": hasCredential(), "accessibility": AXIsProcessTrusted(),
                "attempt_blocked": attemptBlocked(),
                "active_tasks": book.leases.count, "helper_unlocked_desktop": book.ownsUnlock,
                "relock_pending": book.lockPending,
                "idle_lock_seconds": idleLockEnabled ? 900 : 0,
                "last_error": lastError as Any? ?? NSNull(), "setup_open": configuring,
                "display_awake": displayIsAwake(),
                "supports_cold_boot_unlock": false, "supports_automatic_login": false]
    }

    func handle(_ request: [String: Any]) -> [String: Any] {
        do {
            let command = request["command"] as? String ?? ""
            if command == "status" { return status() }
            guard updates.gate.permits(command) else { throw SessionError.updating }
            guard eligible() else { throw SessionError.unsafeSession }
            if unlockInProgress {
                guard command == "lock" || command == "pause" else { throw SessionError.invalidRequest }
                cancelUnlock = true
            }
            if command == "setup" {
                guard session()?.locked == false else { throw SessionError.unsafeSession }
                DispatchQueue.main.async { self.setup() }
                return ["ok": true, "message": "Local secure setup window requested."]
            }
            if command == "request-permissions" {
                guard session()?.locked == false else { throw SessionError.unsafeSession }
                let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                let granted = AXIsProcessTrustedWithOptions([option: true] as CFDictionary)
                return ["ok": true, "accessibility": granted, "message": "Accessibility permission requested from macOS."]
            }
            // Releasing a lease is safe during local setup. Relock is deferred
            // to the timer, which also closes an idle modal before locking.
            if command == "end" && configuring {
                try book.end(token: request["lease"] as? String ?? "")
                return status()
            }
            if configuring {
                guard command == "lock" || command == "pause" else { throw SessionError.notConfigured }
                NSApp.abortModal()
                NSApp.modalWindow?.orderOut(nil)
            }
            switch command {
            case "wake-check":
                var details: [String: Any] = [:]
                let ready = wakeDisplay(eligible: { self.eligible() }, report: { details = $0 })
                try? writeJSON(details, to: base.appendingPathComponent("last-wake.json"))
                return ["ok": ready, "wake": details, "password_attempted": false]
            case "begin":
                guard hasCredential() else { throw SessionError.notConfigured }
                guard enabled else { throw SessionError.disabled }
                let ttl = request["seconds"] as? Double ?? 900
                let token = UUID().uuidString
                guard let initial = session(), initial.eligible(uid: getuid(), identity: identity)
                else { throw SessionError.unsafeSession }
                let wasLocked = initial.locked
                if wasLocked { book.clear() }
                book.expire(now: now)
                // Once the last owned lease expires, finish its relock before
                // accepting any new task, even between watchdog ticks.
                if book.shouldRelock {
                    try relock()
                    throw SessionError.unknownLease
                }
                if wasLocked { try unlock() }
                guard let result = session(), result.eligible(uid: getuid(), identity: identity),
                      !result.locked, enabled else { throw SessionError.unsafeSession }
                // The caller gets the requested duration after a successful
                // unlock. Never overwrite intervening revocations with a copy.
                try book.begin(token: token, ttl: ttl, now: now)
                lastTaskActivity = now
                lastError = nil
                return ["ok": true, "lease": token, "seconds": ttl, "unlocked": wasLocked]
            case "renew":
                guard let state = session(), state.eligible(uid: getuid(), identity: identity)
                else { throw SessionError.unsafeSession }
                guard !state.locked else { book.clear(); throw SessionError.unknownLease }
                try book.renew(token: request["lease"] as? String ?? "", ttl: request["seconds"] as? Double ?? 900, now: now)
                lastTaskActivity = now
            case "end":
                try book.end(token: request["lease"] as? String ?? "")
                if book.shouldRelock { try relock() }
            case "lock": try relock()
            case "pause":
                enabled = false
                // A settings failure must not prevent revocation.
                let saved = (try? persistConfig()) != nil
                try relock()
                guard saved else { throw SessionError.settings }
            case "test-cycle":
                guard enabled, hasCredential() else { throw SessionError.notConfigured }
                guard AXIsProcessTrusted() else { throw SessionError.accessibility }
                guard book.leases.isEmpty, session()?.locked == false else { throw SessionError.invalidRequest }
                var check = try passwordData(); check.resetBytes(in: 0..<check.count)
                guard !attemptBlocked() else { throw SessionError.unlockFailed }
                try relock()
                try unlock()
                try relock()
                lastError = nil
                return ["ok": true, "locked_then_unlocked_then_relocked": true]
            default: throw SessionError.invalidRequest
            }
            lastError = nil
            return status()
        } catch {
            lastError = message(error)
            return ["ok": false, "error": message(error)]
        }
    }

    func revokeUndelivered(_ token: String) {
        guard (try? book.end(token: token)) != nil, book.shouldRelock else { return }
        do { try relock() } catch { lastError = message(error) }
    }

    func startServer() throws {
        let lockPath = base.appendingPathComponent("daemon.lock").path
        let lockFD = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lockFD >= 0, StateFiles.privateFile(lockFD), flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { throw SessionError.unsafeSession }
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw SessionError.unsafeSession }
        try StateFiles.removeStaleSocket(URL(fileURLWithPath: socketPath))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let count = MemoryLayout.size(ofValue: address.sun_path)
        guard socketPath.utf8.count < count else { throw SessionError.invalidRequest }
        withUnsafeMutablePointer(to: &address.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: count) { p in
                _ = socketPath.withCString { strlcpy(p, $0, count) }
            }
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(length)
        let rc = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, length) }
        }
        guard rc == 0, chmod(socketPath, 0o600) == 0, listen(listener, 8) == 0 else { throw SessionError.unsafeSession }
        let listeningFD = listener
        DispatchQueue.global(qos: .utility).async {
            while true {
                let fd = accept(listeningFD, nil, nil)
                if fd < 0 { continue }
                var peerUID: uid_t = 0, peerGID: gid_t = 0
                guard getpeereid(fd, &peerUID, &peerGID) == 0, peerUID == getuid() else { close(fd); continue }
                var timeout = timeval(tv_sec: 3, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                var noSignal: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
                var data = Data(), buffer = [UInt8](repeating: 0, count: 1024)
                let deadline = ProcessInfo.processInfo.systemUptime + 3
                while data.count <= maximumRequestBytes {
                    let remaining = deadline - ProcessInfo.processInfo.systemUptime
                    guard remaining > 0 else { break }
                    var readiness = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                    guard poll(&readiness, 1, Int32(remaining * 1000)) > 0 else { break }
                    let n = read(fd, &buffer, buffer.count)
                    if n <= 0 { break }
                    data.append(contentsOf: buffer.prefix(n))
                    if data.contains(10) { break }
                }
                var response: [String: Any] = ["ok": false, "error": "Invalid request."]
                if let request = validatedRequest(data) {
                    let finished = DispatchSemaphore(value: 0)
                    onMainRunLoop {
                        response = MainActor.assumeIsolated { self.handle(request) }
                        finished.signal()
                    }
                    finished.wait()
                }
                var delivered = false
                if var output = try? JSONSerialization.data(withJSONObject: response, options: [.sortedKeys]) {
                    output.append(10)
                    output.withUnsafeBytes { p in
                        var offset = 0
                        while offset < p.count {
                            let n = write(fd, p.baseAddress! + offset, p.count - offset)
                            if n <= 0 { break }
                            offset += n
                        }
                        delivered = offset == p.count
                    }
                }
                close(fd)
                // If sending the new lease failed, no caller can release it.
                // Revoke only that token. Never interrupt another valid lease.
                if !delivered, let token = response["lease"] as? String {
                    onMainRunLoop {
                        MainActor.assumeIsolated { self.revokeUndelivered(token) }
                    }
                }
            }
        }
    }
}

func message(_ error: Error) -> String {
    (error as? SessionError)?.rawValue ?? "Local operation failed. No credential details were logged."
}

// No command-line password input, credential output, preboot mode, or system
// service mode exists. This executable runs only as the user's GUI helper.
guard CommandLine.arguments.count == 1 else { exit(2) }
umask(0o077)
MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let helper = Helper()
    application.delegate = helper
    application.run()
}
