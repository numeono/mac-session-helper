import AppKit

/// Common AppKit layout. Both executables use these layout and appearance settings.
@MainActor
final class HelperPanel {
    static let width: CGFloat = 464
    static let inset: CGFloat = 24
    static let contentWidth = width - inset * 2

    let window: NSWindow
    let stack = NSStackView()
    let summary = NSTextField(wrappingLabelWithString: "")
    private let heading = NSTextField(wrappingLabelWithString: "")

    init(_ title: String, detail: String, windowTitle: String = "Mac Session Helper",
         canMinimize: Bool = false, closable: Bool = true) {
        var style: NSWindow.StyleMask = [.titled]
        if closable { style.insert(.closable) }
        if canMinimize { style.insert(.miniaturizable) }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 320),
                          styleMask: style, backing: .buffered, defer: false)
        window.title = windowTitle
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 10, left: Self.inset, bottom: 22, right: Self.inset)
        window.contentView = stack

        let icon = NSImageView(image: Self.appIcon)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        icon.widthAnchor.constraint(equalToConstant: 60).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 60).isActive = true
        heading.font = .systemFont(ofSize: 21, weight: .semibold)
        heading.stringValue = title
        summary.font = .systemFont(ofSize: 13)
        summary.textColor = .secondaryLabelColor
        summary.stringValue = detail
        let labels = Self.column([heading, summary], spacing: 4)
        for label in [heading, summary] {
            label.widthAnchor.constraint(equalToConstant: Self.contentWidth - 70).isActive = true
        }
        add(Self.row([icon, labels], spacing: 10))
    }

    private static let appIcon: NSImage = {
        #if UI_TESTS
        if let image = NSImage(contentsOfFile: "assets/AppIcon.png") { return image }
        #endif
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        return SessionMark.menuImage()
    }()

    static func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        return row
    }

    static func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let column = NSStackView(views: views)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = spacing
        return column
    }

    static func button(_ title: String, primary: Bool = false) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.controlSize = .large
        if primary { button.bezelColor = .controlAccentColor }
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    static func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    static func symbol(_ name: String, size: CGFloat, tint: NSColor) -> NSImageView {
        let image = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: size, weight: .medium)
        image.contentTintColor = tint
        image.setAccessibilityElement(false)
        return image
    }

    func add(_ view: NSView, after spacing: CGFloat? = nil) {
        if let previous = stack.arrangedSubviews.last, let spacing {
            stack.setCustomSpacing(spacing, after: previous)
        }
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true
    }

    func divider() {
        let separator = NSBox()
        separator.boxType = .separator
        add(separator)
    }

    func fit() {
        let size = NSSize(width: Self.width, height: ceil(stack.fittingSize.height))
        if size != stack.frame.size {
            let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            window.setContentSize(size)
            if window.isVisible { window.setFrameTopLeftPoint(topLeft) }
        }
        if !window.isVisible { window.center() }
        stack.layoutSubtreeIfNeeded()
    }
}
