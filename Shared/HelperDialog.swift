import AppKit

/// App-owned notices, confirmations and screen-unlock setup use the same
/// controls as AutoFill. System and Keychain prompts belong to macOS.
@MainActor
final class HelperDialog: NSObject {
    let panel: HelperPanel
    let primary: NSButton
    let cancel: NSButton?
    let entry: SecureEntry?
    private var window: NSWindow { panel.window }

    static func screenUnlock() -> HelperDialog {
        HelperDialog("Screen unlocking",
            detail: "Any app running as you can request an unlock. The helper relocks after its last task or 15 idle minutes.",
            action: "Save and enable", entry: SecureEntry())
    }

    static func forgetUnlock() -> HelperDialog {
        HelperDialog("Forget the unlock password?",
            detail: "This turns off screen unlocking and removes its saved password. AutoFill and the idle lock stay as they are.",
            action: "Forget password", destructive: true)
    }

    static func forgetAutoFill() -> HelperDialog {
        HelperDialog("Forget the AutoFill password?",
            detail: "This removes the password saved for AutoFill on this Mac. Your screen unlocking settings stay the same.",
            action: "Forget password", destructive: true)
    }

    init(_ title: String, detail: String, action: String = "Done",
         destructive: Bool = false, entry: SecureEntry? = nil) {
        panel = HelperPanel(title, detail: detail, windowTitle: "Mac Session Helper — \(title)", closable: false)
        self.entry = entry
        primary = HelperPanel.button(action, primary: !destructive)
        cancel = destructive || entry != nil ? HelperPanel.button("Cancel") : nil
        super.init()
        if let entry {
            panel.add(entry.view)
            entry.isEnabled = true
            entry.bind(to: primary)
            panel.add(HelperPanel.note("Saved in this Mac’s local Keychain. Sign in after each restart."), after: 7)
        }
        primary.hasDestructiveAction = destructive
        primary.target = self
        primary.action = #selector(accept)
        var actions = [NSView()]
        if let cancel {
            cancel.target = self
            cancel.action = #selector(dismiss)
            cancel.keyEquivalent = "\u{1b}"
            actions.append(cancel)
        }
        if destructive {
            // Only an explicit press can confirm deletion.
            window.defaultButtonCell = cancel?.cell as? NSButtonCell
            window.initialFirstResponder = cancel
        } else {
            primary.keyEquivalent = "\r"
        }
        actions.append(primary)
        panel.add(HelperPanel.row(actions))
        panel.fit()
    }

    private func finish(_ code: NSApplication.ModalResponse) {
        if let parent = window.sheetParent {
            parent.endSheet(window, returnCode: code)
        } else if NSApp.modalWindow === window {
            NSApp.stopModal(withCode: code)
        }
    }

    @objc private func accept() {
        guard primary.isEnabled, entry?.hasInput != false else { return }
        finish(.OK)
    }

    @objc private func dismiss() { finish(.cancel) }

    func showSheet(on parent: NSWindow, accepted: @escaping () -> Void) {
        precondition(entry == nil)
        parent.beginSheet(window) { [self] response in
            window.orderOut(nil)
            if response == .OK { accepted() }
        }
    }

    @discardableResult
    func show() -> Bool {
        precondition(entry == nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { window.orderOut(nil) }
        return NSApp.runModal(for: window) == .OK
    }

    func requestPassword() -> String? {
        guard let entry else { return nil }
        NSApp.activate(ignoringOtherApps: true)
        // A CLI request can already be on the main queue. Schedule focus on
        // AppKit’s modal run loop so it works there as well as from the menu.
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        let focus = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime < deadline else {
                    timer.invalidate()
                    return
                }
                guard NSApp.isActive, self.window.isKeyWindow else { return }
                timer.invalidate()
                self.entry?.focusIfReady()
            }
        }
        RunLoop.main.add(focus, forMode: .modalPanel)
        defer {
            focus.invalidate()
            entry.clear()
            window.orderOut(nil)
        }
        guard NSApp.runModal(for: window) == .OK else { return nil }
        return entry.take()
    }
}
