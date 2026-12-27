import AppKit

// Presentation only. A fixture can exercise every state without the vault,
// system prompt monitor, login registration or an Accessibility grant.
@MainActor
final class AutoFillSetup {
    let panel: HelperPanel
    var window: NSWindow { panel.window }
    let entry = SecureEntry()
    let permission = HelperPanel.button("Allow access…", primary: true)
    let enroll = HelperPanel.button("Save and enable", primary: true)
    let toggle = HelperPanel.button("Pause AutoFill")
    let start = NSButton(checkboxWithTitle: "Start AutoFill with Mac Session Helper", target: nil, action: nil)
    let forget = HelperPanel.button("Forget password…")
    let report = NSTextField(labelWithString: "")
    private let help = HelperPanel.note("Saved in this Mac’s local Keychain. AutoFill starts with the helper.")
    private let guidance = NSTextField(wrappingLabelWithString: "")
    private let indicator = HelperPanel.symbol("checkmark.circle.fill", size: 16, tint: .systemGreen)
    private let saved: NSStackView
    private let done = HelperPanel.button("Done")

    init(account: String) {
        panel = HelperPanel("Password AutoFill",
            detail: "Fill supported macOS prompts for \(account). Any app can ask, so review each request before you approve.",
            windowTitle: "Mac Session Helper — AutoFill")
        let label = NSTextField(labelWithString: "Mac password saved")
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        report.font = .systemFont(ofSize: 13, weight: .medium)
        saved = HelperPanel.row([indicator, label, NSView(), report])
        guidance.font = .systemFont(ofSize: 13)
        done.target = window
        done.action = #selector(NSWindow.performClose(_:))
        entry.bind(to: enroll)
        panel.add(entry.view)
        panel.add(help, after: 7)
        panel.add(saved)
        panel.add(start, after: 13)
        panel.add(guidance)
        panel.add(HelperPanel.row([toggle, forget, NSView(), done, permission, enroll]))
    }

    func render(enrolled: Bool, access: Bool, paused: Bool, startsAtLogin: Bool,
                storageAvailable: Bool = true, message: String = "") {
        let canEnter = storageAvailable && !enrolled && access
        let wasEnabled = entry.isEnabled
        entry.isEnabled = canEnter
        for view in [entry.view, help, enroll] { view.isHidden = !canEnter }
        saved.isHidden = !enrolled
        permission.isHidden = access || !storageAvailable
        start.isHidden = !enrolled
        start.state = startsAtLogin ? .on : .off
        toggle.title = paused ? "Resume AutoFill" : "Pause AutoFill"
        toggle.isHidden = !enrolled || !access
        toggle.isEnabled = enrolled && access
        forget.isHidden = !enrolled
        forget.isEnabled = enrolled
        done.title = canEnter ? "Cancel" : "Done"
        done.keyEquivalent = canEnter || !permission.isHidden ? "\u{1b}" : "\r"
        done.bezelColor = canEnter || !permission.isHidden ? nil : .controlAccentColor
        enroll.keyEquivalent = canEnter ? "\r" : ""
        permission.keyEquivalent = permission.isHidden ? "" : "\r"
        enroll.isEnabled = canEnter && entry.hasInput
        report.stringValue = !enrolled ? "" : !access ? "Access needed" : paused ? "AutoFill paused" : "AutoFill on"
        report.textColor = !access ? .systemOrange : paused ? .secondaryLabelColor : .labelColor
        let instructions = !storageAvailable ? "Cannot verify the Keychain item. Check the original installation." :
            !access ? "Allow Sensitive Fields AutoFill in System Settings under Privacy & Security → Device Control and Data Access." : ""
        guidance.stringValue = [instructions, message].filter { !$0.isEmpty }.joined(separator: "\n")
        guidance.isHidden = guidance.stringValue.isEmpty
        guidance.textColor = message.isEmpty && storageAvailable ? .labelColor : .systemRed
        panel.fit()
        if canEnter && !wasEnabled { focusWhenActive() }
    }

    func focusWhenActive() {
        DispatchQueue.main.async { [weak self] in self?.entry.focusIfReady() }
    }
}
