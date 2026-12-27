import AppKit

// Screen Sharing may omit the editor. The ordinary window can draw a bounded
// row of dots, but never receives the password, an attributed string or a
// textual representation of the mask. The editor stays in its own window.
private final class PasswordPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PasswordWell: NSButton {
    static let placeholder = "Type your Mac login password"
    static let left: CGFloat = 40
    static let right: CGFloat = 14
    static let pitch: CGFloat = 11
    private(set) var dotCount = 0
    var editing = false { didSet { needsDisplay = true } }

    var capacity: Int { max(1, Int((bounds.width - Self.left - Self.right) / Self.pitch)) }

    func showDots(_ count: Int) {
        dotCount = min(capacity, max(0, count))
        needsDisplay = true
    }

    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .iBeam) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: 2, dy: 2)
        let outline = NSBezierPath(roundedRect: frame, xRadius: 11, yRadius: 11)
        NSColor.textBackgroundColor.setFill()
        outline.fill()
        let accent = NSColor.controlAccentColor
        (editing ? accent : NSColor.tertiaryLabelColor).setStroke()
        outline.lineWidth = editing ? 2.5 : 1
        outline.stroke()
        let color: NSColor = editing ? accent : .secondaryLabelColor
        let key = NSImage(systemSymbolName: "key.horizontal.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color]))
        key?.draw(in: NSRect(x: 13, y: bounds.midY - 5.5, width: 19, height: 11))
        if dotCount > 0 {
            NSColor.labelColor.setFill()
            for i in 0..<dotCount {
                NSBezierPath(ovalIn: NSRect(x: Self.left + 2 + CGFloat(i) * Self.pitch,
                                            y: bounds.midY - 3.5, width: 7, height: 7)).fill()
            }
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.secondaryLabelColor
            ]
            let text = Self.placeholder as NSString
            let height = text.size(withAttributes: attrs).height
            text.draw(at: NSPoint(x: Self.left + 2, y: round(bounds.midY - height / 2)), withAttributes: attrs)
        }
    }
}

@MainActor
final class SecureEntry: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let button = PasswordWell()
    let hint = NSTextField(labelWithString: "")
    private let field = NSSecureTextField()
    private let panel = PasswordPanel(contentRect: .zero, styleMask: .borderless,
                                      backing: .buffered, defer: false)
    let view = NSStackView()
    private(set) var hasInput = false
    var inputChanged: (() -> Void)?
    var submit: (() -> Void)?
    var isEnabled: Bool {
        get { button.isEnabled }
        set {
            button.isEnabled = newValue
            button.window?.invalidateCursorRects(for: button)
            if !newValue { clear() }
            updateHint()
        }
    }

    override init() {
        super.init()
        let label = NSTextField(labelWithString: "Current Mac login password")
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        hint.font = .systemFont(ofSize: 12, weight: .medium)
        hint.alignment = .right
        let line = HelperPanel.row([label, NSView(), hint])
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 6
        for item in [line, button] {
            view.addArrangedSubview(item)
            item.widthAnchor.constraint(equalToConstant: HelperPanel.contentWidth).isActive = true
        }
        button.isBordered = false
        button.target = self
        button.action = #selector(begin)
        button.heightAnchor.constraint(equalToConstant: 48).isActive = true
        button.title = PasswordWell.placeholder
        button.setAccessibilityLabel("Enter current Mac login password")
        button.setAccessibilityHelp("Opens the secure password field. Press Return to save.")
        // Best effort for older Screen Sharing clients. Modern macOS does
        // not guarantee capture exclusion. Both views must mask their input.
        panel.sharingType = .none
        panel.worksWhenModal = true
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.delegate = self
        panel.title = "Current Mac login password"
        field.placeholderString = PasswordWell.placeholder
        field.setAccessibilityLabel("Current Mac login password")
        field.delegate = self
        field.isBezeled = false
        field.isBordered = false
        field.focusRingType = .none
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.font = .systemFont(ofSize: 15)
        (field.cell as? NSSecureTextFieldCell)?.echosBullets = true
        panel.backgroundColor = .textBackgroundColor
        panel.contentView = field
        panel.initialFirstResponder = field
        isEnabled = false
        NotificationCenter.default.addObserver(self, selector: #selector(clear),
            name: NSApplication.didResignActiveNotification, object: NSApp)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clear),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clear),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    func bind(to save: NSButton) {
        inputChanged = { [weak self, weak save] in
            guard let self else { return }
            save?.isEnabled = self.isEnabled && self.hasInput
        }
        submit = { [weak save] in save?.performClick(nil) }
        inputChanged?()
    }

    func focusIfReady() {
        guard button.window?.isKeyWindow == true, panel.parent == nil else { return }
        begin()
    }

    @objc func begin() {
        guard isEnabled, !button.isHiddenOrHasHiddenAncestor, let host = button.window,
              host.isVisible, !host.isMiniaturized, host.attachedSheet == nil, NSApp.isActive,
              NSApp.modalWindow == nil || NSApp.modalWindow === host else { return }
        host.contentView?.layoutSubtreeIfNeeded()
        let height = ceil(field.fittingSize.height)
        let rect = button.convert(NSRect(x: PasswordWell.left, y: floor((button.bounds.height - height) / 2),
                                        width: button.bounds.width - PasswordWell.left - PasswordWell.right,
                                        height: height), to: nil)
        panel.setFrame(host.convertToScreen(rect), display: true)
        if panel.parent == nil { host.addChildWindow(panel, ordered: .above) }
        panel.makeKeyAndOrderFront(nil)
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        updateHint()
    }

    private func updateHint() {
        let editing = NSApp.isActive && panel.isKeyWindow && field.currentEditor() != nil &&
            field.currentEditor() === panel.firstResponder
        button.editing = editing
        hint.textColor = editing ? .controlAccentColor : .secondaryLabelColor
        if !isEnabled {
            hint.stringValue = ""
        } else if hasInput {
            hint.stringValue = "Return to save"
        } else if editing {
            hint.stringValue = "Ready to type"
        } else {
            hint.stringValue = "Click to type"
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)), isEnabled, hasInput,
           textView === field.currentEditor(), let submit {
            submit()
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            clear()
            return true
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) { updateHint() }
    func windowDidResignKey(_ notification: Notification) { updateHint() }
    func controlTextDidBeginEditing(_ notification: Notification) { updateHint() }
    func controlTextDidEndEditing(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateHint() }
    }
    func controlTextDidChange(_ notification: Notification) {
        guard isEnabled, panel.parent != nil, let editor = field.currentEditor() as? NSTextView else { return }
        // Count only visible graphemes inside the private editor. Never copy
        // individual characters, strings, undo data or selected ranges to the host.
        var count = 0
        if let text = editor.textStorage?.mutableString {
            var offset = 0
            while offset < text.length && count < button.capacity {
                offset = NSMaxRange(text.rangeOfComposedCharacterSequence(at: offset))
                count += 1
            }
        }
        button.showDots(count)
        hasInput = button.dotCount > 0
        updateHint()
        inputChanged?()
    }

    @objc func clear() {
        field.abortEditing()
        field.stringValue = ""
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        button.showDots(0)
        hasInput = false
        updateHint()
        inputChanged?()
    }

    func take() -> String {
        defer { clear() }
        guard isEnabled, hasInput else { return "" }
        return field.stringValue
    }
}
