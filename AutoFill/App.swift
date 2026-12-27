import AppKit
import OpenDirectory


@main @MainActor final class MacAutoFill: NSObject, NSApplicationDelegate {
    private let vault = Vault(service: Vault.embeddedService)
    private let ref = UUID(uuidString: "6F4F2F1A-7696-49C9-9A96-52EB4345A811")!
    private var gate = OncePerPrompt<Prompt>()
    private var owner: NSRunningApplication?
    private let automaticStartKey = "StartWithSessionHelper"
    private var startsWithHelper: Bool {
        get { UserDefaults.standard.bool(forKey: automaticStartKey) }
        set { UserDefaults.standard.set(newValue, forKey: automaticStartKey) }
    }
    private let setup = AutoFillSetup(account: NSFullUserName())
    private var entry: SecureEntry { setup.entry }
    private var window: NSWindow { setup.window }
    private var hasAccess = false
    private var storageAvailable = true
    private var enrolled = false
    private var paused = true
    private var lastMessage = ""
    private let pauseKey = "EmbeddedAutoFillPaused"

    static func main() {
        guard getuid() != 0, getuid() == geteuid(), Vault.disablePrompts(),
              let parent = Companion.installed.trustedParent() else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = MacAutoFill()
        delegate.owner = parent
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        let background = CommandLine.arguments.dropFirst().elementsEqual(["--background"])
        guard !background || startsWithHelper else { NSApp.terminate(nil); return }
        setupView()
        do {
            enrolled = try vault.isEnrolled(ref)
            paused = !enrolled || UserDefaults.standard.object(forKey: pauseKey) as? Bool != false
        } catch {
            storageAvailable = false
        }
        refresh()
        if !background { showSetup() }
        Timer.scheduledTimer(timeInterval: 0.4, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
    }

    private func setupView() {
        setup.toggle.target = self
        setup.toggle.action = #selector(pause)
        setup.start.target = self
        setup.start.action = #selector(changeLogin)
        setup.permission.target = self
        setup.permission.action = #selector(requestAccess)
        setup.enroll.target = self
        setup.enroll.action = #selector(save)
        setup.forget.target = self
        setup.forget.action = #selector(confirmRemoval)
        NotificationCenter.default.addObserver(self, selector: #selector(setupClosed),
            name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func clearInput() { entry.clear() }

    @objc private func setupClosed() {
        clearInput()
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func showSetup() {
        refresh()
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        setup.focusWhenActive()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetup()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard owner != nil else { return }
        refresh()
        setup.focusWhenActive()
    }

    private func refresh() {
        let access = AXIsProcessTrusted()
        hasAccess = access
        setup.render(enrolled: enrolled, access: access, paused: paused,
                     startsAtLogin: startsWithHelper, storageAvailable: storageAvailable, message: lastMessage)
    }

    @objc private func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        refresh()
    }

    @objc private func changeLogin() {
        guard enrolled else { return }
        startsWithHelper = setup.start.state == .on
        refresh()
    }

    private func setPaused(_ state: Bool) {
        gate.resetFocus()
        paused = state
        UserDefaults.standard.set(state, forKey: pauseKey)
        lastMessage = ""
        refresh()
    }

    @objc private func pause() { if enrolled { setPaused(!paused) } }

    @objc private func save() {
        var value = entry.take()
        defer { value = "" }
        guard storageAvailable, !enrolled, !value.isEmpty, let current = activeSession() else { refresh(); return }
        guard value.utf16.count <= 1024 else {
            lastMessage = "Password is too long. Nothing saved."
            refresh()
            return
        }
        do {
            let directory = try ODNode(session: ODSession.default(), type: UInt32(kODNodeTypeLocalNodes))
            let record = try directory.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
            try record.verifyPassword(value)
        } catch {
            lastMessage = "Could not verify the local Mac password. Nothing saved."
            refresh()
            return
        }
        do {
            guard activeSession() == current else { refresh(); return }
            try vault.enroll(value, ref: ref)
            enrolled = true
            startsWithHelper = true
            setPaused(false)
        } catch {
            lastMessage = "Could not save or verify the local Keychain item."
            refresh()
        }
    }

    @objc private func confirmRemoval() {
        guard enrolled, window.attachedSheet == nil else { return }
        HelperDialog.forgetAutoFill().showSheet(on: window) { [weak self] in self?.remove() }
    }

    private func remove() {
        guard enrolled else { return }
        setPaused(true)
        do {
            try vault.delete(ref)
            enrolled = false
            startsWithHelper = false
            lastMessage = "Password removed. AutoFill is off."
        } catch { lastMessage = "AutoFill paused. Check the Keychain item." }
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) { clearInput() }

    @objc private func tick() {
        guard let owner, !owner.isTerminated else {
            clearInput()
            NSApp.terminate(nil)
            return
        }
        let access = AXIsProcessTrusted()
        if access != hasAccess { refresh() }
        guard enrolled, !paused, access, window.attachedSheet == nil else {
            gate.resetFocus()
            return
        }
        let target = Prompt.current()
        guard gate.ready(target), let target, Prompt.current() == target else { return }
        do {
            var value = try vault.read(ref)
            defer { value = "" }
            guard !owner.isTerminated, !paused, AXIsProcessTrusted() else { return }
            if !target.fill(value) {
                lastMessage = "Prompt changed or refused the fill. No retry."
                refresh()
            }
        } catch {
            setPaused(true)
            lastMessage = "Keychain unavailable. AutoFill paused."
            refresh()
        }
    }
}
