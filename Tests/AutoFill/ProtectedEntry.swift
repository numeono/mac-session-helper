// In-process AppKit component check. No Vault, authentication, Accessibility,
// system prompts or real values. Run separately from the headless tests.
import AppKit

@main @MainActor final class EntryTest: NSObject, NSApplicationDelegate {
    private let setup = AutoFillSetup(account: "Sample User")
    private var entry: SecureEntry { setup.entry }
    private var host: NSWindow { setup.window }
    private var submitted: String?

    @objc private func commitTestValue() { submitted = entry.take() }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["SETUP_DARK"] == "1" ? .darkAqua : .aqua)
        let delegate = EntryTest()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        host.title = "Synthetic AutoFill check — no input needed"
        setup.render(enrolled: false, access: false, paused: true, startsAtLogin: false)
        host.center()
        host.makeKeyAndOrderFront(nil)
        host.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { self.checkEntry() }
    }

    private func require(_ ok: Bool, _ message: String) {
        if !ok {
            print("FAIL \(message)")
            exit(1)
        }
    }

    private func checkEntry(remaining: Int = 70) {
        if (!NSApp.isActive || !host.isKeyWindow) && remaining > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.checkEntry(remaining: remaining - 1)
            }
            return
        }
        require(NSApp.isActive, "test app did not become active")
        require(host.isKeyWindow, "test window did not become key")
        entry.begin()
        require(host.childWindows?.isEmpty != false, "disabled input opened")
        setup.render(enrolled: false, access: true, paused: true, startsAtLogin: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.checkEditor() }
    }

    private func checkEditor() {
        guard let panel = host.childWindows?.first, let field = panel.contentView as? NSSecureTextField,
              let editor = field.currentEditor() as? NSTextView else {
            print("FAIL missing secure editor")
            exit(1)
        }
        require(panel.sharingType == .none && host.sharingType != .none, "privacy boundary")
        require((field.cell as? NSSecureTextFieldCell)?.echosBullets == true, "local masking")
        require(field.window === panel && editor.window === panel, "private editor placement")
        require(host.convertToScreen(entry.button.convert(entry.button.bounds, to: nil)).contains(panel.frame)
                && panel.frame.height >= 16 && panel.frame.width >= 300, "field alignment")
        require(entry.button.editing && field.placeholderString == PasswordWell.placeholder, "field appearance")
        require(panel.isKeyWindow && editor === panel.firstResponder &&
                entry.hint.stringValue.hasPrefix("Ready to type"), "focus feedback")
        do { try renderTestView(host.contentView!, name: "focused-field") }
        catch { print("FAIL rendering test view"); exit(1) }
        let marker = String(UUID().uuidString.prefix(9))
        let insertion = NSRange(location: NSNotFound, length: 0)
        editor.insertText("A", replacementRange: insertion)
        require(entry.button.dotCount == 1, "first character")
        editor.insertText("BCD", replacementRange: insertion)
        require(entry.button.dotCount == 4, "bulk insertion")
        editor.deleteBackward(nil)
        require(entry.button.dotCount == 3, "backspace")
        editor.insertText("Z", replacementRange: NSRange(location: 0, length: 2))
        require(entry.button.dotCount == 2, "replacement")
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        require(entry.button.dotCount == 0 && !entry.hasInput && !setup.enroll.isEnabled, "delete all")
        editor.insertText("e\u{301}🔐", replacementRange: insertion)
        require(entry.button.dotCount == 2, "composed characters")
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        editor.insertText(marker, replacementRange: NSRange(location: NSNotFound, length: 0))
        require(entry.hasInput && setup.enroll.isEnabled && entry.button.dotCount == marker.count &&
                entry.hint.stringValue.hasPrefix("Return to save"), "entry feedback")
        require(!entry.hint.stringValue.contains(marker) && !entry.button.title.contains(marker), "display leakage")
        do { try renderTestView(host.contentView!, name: "autofill-dots") }
        catch { print("FAIL rendering AutoFill"); exit(1) }
        host.makeKeyAndOrderFront(nil)
        require(entry.take() == marker, "commit across window focus change")
        require(!entry.hasInput && entry.button.dotCount == 0 && field.stringValue.isEmpty && panel.parent == nil &&
                !panel.isVisible && entry.take().isEmpty, "one-shot clearing")
        entry.button.performClick(nil)
        guard let again = field.currentEditor() as? NSTextView else {
            print("FAIL cannot re-enter")
            exit(1)
        }
        again.insertText(marker, replacementRange: NSRange(location: NSNotFound, length: 0))
        require(entry.hasInput, "second input")
        setup.enroll.target = self
        setup.enroll.action = #selector(commitTestValue)
        again.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        require(submitted == marker && !entry.hasInput && !setup.enroll.isEnabled, "return commits and clears once")
        submitted = nil
        entry.begin()
        guard let third = field.currentEditor() as? NSTextView else { exit(1) }
        third.insertText(marker, replacementRange: NSRange(location: NSNotFound, length: 0))
        third.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        require(!entry.hasInput && entry.button.dotCount == 0 && entry.take().isEmpty && !panel.isVisible, "escape cancels")
        entry.begin()
        guard let fourth = field.currentEditor() as? NSTextView else { exit(1) }
        let long = String(repeating: marker, count: 16)
        fourth.insertText(long, replacementRange: insertion)
        require(entry.button.dotCount == entry.button.capacity && entry.take() == long, "mask width never limits input")
        entry.begin()
        guard let fifth = field.currentEditor() as? NSTextView else { exit(1) }
        fifth.insertText(marker, replacementRange: insertion)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        require(!entry.hasInput && entry.button.dotCount == 0 && field.stringValue.isEmpty, "clear on app switch")
        entry.begin()
        guard let sixth = field.currentEditor() as? NSTextView else { exit(1) }
        sixth.insertText(marker, replacementRange: insertion)
        entry.isEnabled = false
        require(!entry.hasInput && field.stringValue.isEmpty && !panel.isVisible &&
                entry.take().isEmpty && entry.hint.stringValue.isEmpty, "clear on disable")
        print("PASS visible setup, protected field editor, focus indicator, dummy entry, consume and clear")
        host.orderOut(nil)
        checkUnlock(save: true)
        checkUnlock(save: false)
        print("PASS modal screen unlock setup, protected editor, masked feedback, Return, Cancel and scrubbing")
        checkSheet()
    }

    private func checkSheet() {
        setup.render(enrolled: true, access: true, paused: false, startsAtLogin: true)
        host.makeKeyAndOrderFront(nil)
        var accepted = false
        let dialog = HelperDialog.forgetAutoFill()
        dialog.showSheet(on: host) { accepted = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.require(self.host.attachedSheet === dialog.panel.window, "confirmation sheet")
            dialog.cancel!.performClick(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.require(self.host.attachedSheet == nil && !accepted, "cancel preserves enrollment")
                print("PASS removal confirmation cancels without invoking the destructive callback")
                NSApp.terminate(nil)
            }
        }
    }

    private func checkUnlock(save: Bool) {
        let modal = HelperDialog.screenUnlock()
        let window = modal.panel.window
        window.title = "Synthetic unlock check — no input needed"
        let marker = String(UUID().uuidString.prefix(10))
        let timeout = Date().addingTimeInterval(4)
        var interacted = false
        let timer = Timer(timeInterval: 0.075, repeats: true) { timer in
            MainActor.assumeIsolated {
                self.require(Date() < timeout, "modal did not focus")
                guard let entry = modal.entry, let panel = window.childWindows?.first,
                      let field = panel.contentView as? NSSecureTextField,
                      let editor = field.currentEditor() as? NSTextView, panel.isKeyWindow else { return }
                timer.invalidate()
                self.require(panel.sharingType == .none && panel.worksWhenModal && NSApp.modalWindow === window,
                             "protected modal entry")
                editor.insertText(marker, replacementRange: NSRange(location: NSNotFound, length: 0))
                self.require(entry.button.dotCount == marker.count && modal.primary.isEnabled, "modal mask")
                interacted = true
                if save {
                    do { try renderTestView(modal.panel.stack, name: "unlock-dots") }
                    catch { print("FAIL rendering unlock"); exit(1) }
                    editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                } else {
                    modal.cancel!.performClick(nil)
                }
            }
        }
        let watchdog = Timer(timeInterval: 5, repeats: false) { _ in
            MainActor.assumeIsolated { print("FAIL modal timeout"); exit(1) }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        RunLoop.main.add(watchdog, forMode: .modalPanel)
        let result = modal.requestPassword()
        timer.invalidate()
        watchdog.invalidate()
        require(interacted && (save ? result == marker : result == nil), "modal result")
        require(modal.entry?.button.dotCount == 0 && modal.entry?.hasInput == false &&
                !window.isVisible && window.childWindows?.isEmpty != false, "closed modal")
    }
}
