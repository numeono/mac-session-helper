// Compiles with Shared/SessionMark.swift. Only the app tile has color.
// Render every target size from geometry, including the small optical master.
import AppKit
import ImageIO

@main enum Icon {
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
        let values = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
        return CGColor(colorSpace: rgb, components: values + [alpha])!
    }

    static func tile() -> CGPath {
        let path = CGMutablePath()
        // Continuous curvature. The central portions of each edge stay flat.
        for i in 0..<4 {
            var t = CGAffineTransform(translationX: 512, y: 512)
            t = t.rotated(by: CGFloat(i) * .pi / 2)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(t) }
            if i == 0 { path.move(to: p(0, -412)) }
            path.addLine(to: p(126, -412))
            path.addCurve(to: p(327, -382), control1: p(244, -412), control2: p(285, -405))
            path.addCurve(to: p(382, -327), control1: p(351, -369), control2: p(369, -351))
            path.addCurve(to: p(412, -126), control1: p(405, -285), control2: p(412, -244))
            path.addLine(to: p(412, 0))
        }
        path.closeSubpath()
        return path
    }

    static func image(_ size: Int) -> CGImage {
        let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(size) / 1024
        c.scaleBy(x: scale, y: scale)
        let plate = tile()
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 24 * scale, color: color(0x071846, alpha: 0.25))
        c.addPath(plate)
        c.setFillColor(color(0x143794))
        c.fillPath()
        c.restoreGState()

        c.addPath(plate)
        c.clip()
        let base = CGGradient(colorsSpace: rgb,
            colors: [color(0x42D1F8), color(0x136DF1), color(0x203DCF), color(0x2822A2)] as CFArray,
            locations: [0, 0.44, 0.83, 1])!
        c.drawLinearGradient(base, start: CGPoint(x: 332, y: 963), end: CGPoint(x: 645, y: 60),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let rim = CGGradient(colorsSpace: rgb,
            colors: [color(0x44C8FF, alpha: 0.47), color(0x44C8FF, alpha: 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(rim, startCenter: CGPoint(x: 70, y: 0), startRadius: 0,
                             endCenter: CGPoint(x: 70, y: 0), endRadius: 550, options: [])
        if size >= 64 {
            c.addPath(plate)
            c.setLineWidth(9)
            c.setStrokeColor(color(0xFFFFFF, alpha: 0.21))
            c.strokePath()
        }

        let compact = size <= 32
        let edge: CGFloat = compact ? 630 : 577
        let frame = CGRect(x: 512 - edge / 2, y: 526 - edge / 2, width: edge, height: edge)
        c.saveGState()
        if !compact {
            c.setShadow(offset: CGSize(width: 0, height: -16 * scale),
                        blur: 22 * scale, color: color(0x001274, alpha: 0.32))
        }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        SessionMark.draw(in: c, rect: frame, color: color(0xFFFFFF), compact: compact)
        c.endTransparencyLayer()
        c.restoreGState()
        return c.makeImage()!
    }

    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for pt in [16, 32, 128, 256, 512] {
            for factor in [1, 2] {
                let suffix = factor == 2 ? "@2x" : ""
                let url = directory.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png")
                let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(target, image(pt * factor), nil)
                precondition(CGImageDestinationFinalize(target))
            }
        }
    }
}
