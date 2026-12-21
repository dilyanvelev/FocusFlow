// Generates Resources/dmg-background.tiff (660 x 400 pt, with a @2x representation) for the installer window.
// Run: swift Scripts/make_dmg_background.swift
import AppKit

let W = 660.0, H = 400.0
func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(scale: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * scale, pixelsHigh: Int(H) * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)            // points: the @2x rep has twice the pixels at the same size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    NSGradient(colors: [color(0xFAFAFB), color(0xE4E4E9)])!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)
    // soft glow behind the middle
    NSGradient(colors: [color(0xFF6B6B, 0.14), color(0xFF6B6B, 0)])!
        .draw(fromCenter: NSPoint(x: W / 2, y: H / 2 + 10), radius: 0, toCenter: NSPoint(x: W / 2, y: H / 2 + 10), radius: 260, options: [])

    func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color c: NSColor, centerX: CGFloat, y: CGFloat) {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c]
        let str = NSAttributedString(string: s, attributes: a)
        let w = str.size().width
        str.draw(at: NSPoint(x: centerX - w / 2, y: y))
    }
    text("Инсталиране на FocusFlow", size: 20, weight: .semibold, color: color(0x1D1D1F), centerX: W / 2, y: H - 58)
    text("Плъзни приложението в папката Applications", size: 13, weight: .regular, color: color(0x6E6E73), centerX: W / 2, y: H - 82)

    // Arrow between the two icons (icon centres are at x = 165 and 495, y = 185 from the top).
    let cy = H - 185
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 260, y: cy)); line.line(to: NSPoint(x: 395, y: cy))
    line.lineWidth = 3; line.lineCapStyle = .round
    let dash: [CGFloat] = [1, 9]; line.setLineDash(dash, count: 2, phase: 0)
    color(0xFF6B6B).setStroke(); line.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 384, y: cy + 14)); head.line(to: NSPoint(x: 404, y: cy)); head.line(to: NSPoint(x: 384, y: cy - 14))
    head.lineWidth = 4; head.lineCapStyle = .round; head.lineJoinStyle = .round
    color(0xFF6B6B).setStroke(); head.stroke()

    text("След копирането стартирай FocusFlow от Applications или Launchpad", size: 11, weight: .regular, color: color(0x6E6E73), centerX: W / 2, y: 44)
    text("Първо стартиране: десен бутон върху FocusFlow → Отвори", size: 11, weight: .regular, color: color(0x8E8E93), centerX: W / 2, y: 26)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// One multi-representation TIFF: the 2x bitmap has twice the pixels at the same point size, so it is stored with
// 144 dpi. (Finder picks the @2x image only with that metadata; without it the picture is shown at double size.)
let image = NSImage(size: NSSize(width: W, height: H))
image.addRepresentation(render(scale: 1))
image.addRepresentation(render(scale: 2))
try! image.tiffRepresentation!.write(to: URL(fileURLWithPath: "Resources/dmg-background.tiff"))
