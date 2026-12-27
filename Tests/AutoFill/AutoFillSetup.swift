import AppKit

// No application delegate, actual account, credentials, permission requests,
// login-item changes or system windows. Render this fixture's own view only.
@main @MainActor struct SetupTests {
    static func main() throws {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["SETUP_DARK"] == "1" ? .darkAqua : .aqua)
        let setup = AutoFillSetup(account: "Sample User")
        let window = setup.window
        let entry = setup.entry
        let stack = window.contentView as! NSStackView
        func verify(_ name: String) throws {
            stack.layoutSubtreeIfNeeded()
            let rect = stack.bounds
            precondition(rect.width == HelperPanel.width && rect.height > 150 && rect.height < 500, "\(name) size \(rect)")
            let visible = stack.arrangedSubviews.filter { !$0.isHidden }
            for view in visible {
                precondition(rect.contains(view.frame), "\(name) bounds \(view.frame) outside \(rect)")
            }
            try renderTestView(stack, name: name)
        }
        setup.render(enrolled: false, access: false, paused: true, startsAtLogin: false)
        precondition(!setup.permission.isHidden && entry.view.isHidden && !entry.isEnabled && setup.enroll.isHidden)
        try verify("allow-access")
        setup.render(enrolled: false, access: true, paused: true, startsAtLogin: false)
        precondition(setup.permission.isHidden && !setup.enroll.isHidden && !setup.enroll.isEnabled)
        precondition(entry.isEnabled && !entry.view.isHidden && entry.button.title == PasswordWell.placeholder)
        precondition(entry.button.frame.width == HelperPanel.contentWidth && entry.button.frame.height == 48)
        precondition(entry.hint.stringValue.contains("Click to type"))
        try verify("password-field")
        setup.render(enrolled: true, access: true, paused: false, startsAtLogin: true)
        precondition(!entry.isEnabled && entry.view.isHidden && setup.enroll.isHidden && setup.forget.isEnabled)
        precondition(setup.report.stringValue.hasPrefix("AutoFill on") && setup.start.state == .on && setup.toggle.title == "Pause AutoFill")
        try verify("password-saved")
        setup.render(enrolled: true, access: false, paused: false, startsAtLogin: true)
        precondition(!setup.permission.isHidden && entry.view.isHidden && setup.report.stringValue.contains("Access needed"))
        try verify("access-lost")
        setup.render(enrolled: true, access: true, paused: true, startsAtLogin: false)
        precondition(setup.report.stringValue.hasPrefix("AutoFill paused") && setup.start.state == .off && setup.toggle.title == "Resume AutoFill")
        try verify("paused")
        setup.render(enrolled: false, access: true, paused: true, startsAtLogin: false, storageAvailable: false)
        precondition(!entry.isEnabled && entry.view.isHidden && setup.enroll.isHidden && !setup.forget.isEnabled)
        try verify("unavailable")
        let password = HelperDialog.screenUnlock()
        precondition(!password.primary.isEnabled && password.cancel != nil && password.entry?.isEnabled == true)
        try renderTestView(password.panel.stack, name: "screen-unlock")
        let status = HelperDialog("Mac password saved", detail: "Screen unlocking is enabled for desktop tasks on this Mac.")
        try renderTestView(status.panel.stack, name: "screen-saved")
        let remove = HelperDialog.forgetAutoFill()
        precondition(remove.primary.hasDestructiveAction && remove.primary.keyEquivalent.isEmpty)
        precondition(remove.panel.window.defaultButtonCell === remove.cancel?.cell)
        try renderTestView(remove.panel.stack, name: "confirm-removal")
        let removeUnlock = HelperDialog.forgetUnlock()
        precondition(removeUnlock.primary.hasDestructiveAction && removeUnlock.primary.keyEquivalent.isEmpty)
        precondition(removeUnlock.panel.window.defaultButtonCell === removeUnlock.cancel?.cell)
        try renderTestView(removeUnlock.panel.stack, name: "confirm-unlock-removal")
        let overview = Overview()
        overview.update(enabled: true, blocked: false, trusted: true, credential: true,
                        locked: false, tasks: 0, conflict: false, build: "Version 2.1.0 (local build, updates off)")
        guard let body = overview.window.contentView as? NSStackView else { fatalError() }
        body.layoutSubtreeIfNeeded()
        precondition(body.bounds.width == HelperPanel.width && body.arrangedSubviews.allSatisfy { body.bounds.contains($0.frame) })
        precondition(overview.autoFill.isEnabled)
        try renderTestView(body, name: "overview")
        overview.update(enabled: false, blocked: true, trusted: false, credential: false,
                        locked: true, tasks: 1, conflict: true, build: "Local")
        precondition(!overview.autoFill.isEnabled && overview.unlock.title.hasPrefix("Set up"))
        try renderTestView(body, name: "overview-conflict")
        print("PASS overview and duplicate protection")
        print("PASS setup layout, password field, saved, paused, access and Keychain states")
    }
}
