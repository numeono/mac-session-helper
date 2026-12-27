import AppKit

/// One silhouette for the menu bar, the setup windows and the application icon.
/// The three counters are cut out so the same shape works as a template image.
enum SessionMark {
    static func draw(in context: CGContext, rect: CGRect, color: CGColor, compact: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 100, y: rect.height / 100)
        context.setStrokeColor(color)
        context.setLineWidth(compact ? 13.5 : 11.5)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: 28, y: 43))
        context.addLine(to: CGPoint(x: 28, y: 65))
        context.addArc(center: CGPoint(x: 50, y: 65), radius: 22,
                       startAngle: .pi, endAngle: 0, clockwise: true)
        context.addLine(to: CGPoint(x: 72, y: 63))
        context.strokePath()

        let radius: CGFloat = compact ? 7 : 5.4
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect: CGRect(x: 5, y: 7, width: 90, height: 41),
                               cornerWidth: 20.5, cornerHeight: 20.5, transform: nil))
        for x: CGFloat in [30, 50, 70] {
            context.addEllipse(in: CGRect(x: x - radius, y: 27.5 - radius, width: radius * 2, height: radius * 2))
        }
        context.fillPath(using: .evenOdd)
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context, rect: bounds, color: NSColor.black.cgColor, compact: true)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mac Session Helper"
        return image
    }
}
