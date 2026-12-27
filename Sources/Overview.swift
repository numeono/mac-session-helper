import AppKit

// The coordinator knows its own state. Only the embedded process can report
// AutoFill enrollment, pause state and prompt access in its settings.
@MainActor
final class Overview {
    let panel = HelperPanel("Mac Session Helper", detail: "", canMinimize: true)
    var window: NSWindow { panel.window }
    let unlock = NSButton(title: "Set up…", target: nil, action: nil)
    let autoFill = NSButton(title: "Settings…", target: nil, action: nil)
    let refresh = NSButton(title: "Refresh", target: nil, action: nil)
    let version = HelperPanel.note("")
    private let screen = NSTextField(wrappingLabelWithString: "")
    private let prompts = NSTextField(wrappingLabelWithString: "")

    init() {
        func feature(_ name: String, symbol: String, caption: NSTextField, action: NSButton) {
            let icon = HelperPanel.symbol(symbol, size: 18, tint: .controlAccentColor)
            icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
            let title = NSTextField(labelWithString: name)
            title.font = .systemFont(ofSize: 14, weight: .semibold)
            caption.font = .systemFont(ofSize: 13)
            caption.textColor = .secondaryLabelColor
            caption.widthAnchor.constraint(equalToConstant: HelperPanel.contentWidth - 154).isActive = true
            action.widthAnchor.constraint(equalToConstant: 102).isActive = true
            let labels = HelperPanel.column([title, caption], spacing: 4)
            panel.add(HelperPanel.row([icon, labels, action], spacing: 12))
        }
        panel.divider()
        feature("Screen unlocking", symbol: "lock.display", caption: screen, action: unlock)
        feature("Password AutoFill", symbol: "ellipsis.rectangle", caption: prompts, action: autoFill)
        panel.divider()
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        refresh.imagePosition = .imageLeading
        refresh.bezelStyle = .rounded
        refresh.controlSize = .small
        refresh.setAccessibilityLabel("Refresh status")
        autoFill.setAccessibilityLabel("Open AutoFill settings")
        panel.add(HelperPanel.row([version, NSView(), refresh]), after: 11)
    }

    func update(enabled: Bool, blocked: Bool, trusted: Bool, credential: Bool, locked: Bool?, tasks: Int,
                conflict: Bool, build: String) {
        let desktop = locked.map { $0 ? "Desktop locked" : "Desktop unlocked" } ?? "Desktop state unknown"
        let count = tasks == 0 ? "No active tasks" : "\(tasks) active \(tasks == 1 ? "task" : "tasks")"
        panel.summary.stringValue = "\(desktop). \(count)."
        screen.stringValue = blocked ? "Update your password after the failed unlock attempt." :
            !trusted ? "Allow Device Control and Data Access in System Settings." :
            !credential ? "Save your login password to get started." :
            enabled ? "On. Tasks can renew a 15-minute lease." : "Paused. Resume from the menu bar."
        unlock.title = credential ? "Password…" : "Set up…"
        unlock.setAccessibilityLabel(credential ? "Update unlock password" : "Set up screen unlocking")
        prompts.stringValue = conflict
            ? "Quit the separate AutoFill app to use these settings."
            : "Fill supported macOS prompts. You decide what to approve."
        autoFill.isEnabled = !conflict
        version.stringValue = build
        panel.fit()
    }
}
