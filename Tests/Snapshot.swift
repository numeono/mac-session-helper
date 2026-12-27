import AppKit

// Render only synthetic, credential-free views owned by a test executable.
// Never screenshot a desktop, a real password field or another app.
@MainActor func renderTestView(_ view: NSView, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SETUP_TEST_IMAGES"] else { return }
    view.layoutSubtreeIfNeeded()
    let rect = view.bounds
    let bitmap = view.bitmapImageRepForCachingDisplay(in: rect)!
    view.cacheDisplay(in: rect, to: bitmap)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.windowBackgroundColor.setFill()
    rect.fill(using: .destinationOver)
    NSGraphicsContext.restoreGraphicsState()
    let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
}
