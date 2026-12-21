// Generates Resources/AppIcon.icns. Run: swift Scripts/make_icon.swift
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Icon body: 824 pt squircle centred in the 1024 canvas (Apple's macOS icon grid), soft drop shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
color(0x18181B).setFill(); path.fill()
cg.restoreGState()

path.addClip()
NSGradient(colors: [color(0x2E2E33), color(0x18181B)])!.draw(in: body, angle: -90)

// Ring track + progress arc.
let center = NSPoint(x: 512, y: 512)
let radius: CGFloat = 255
func arc(from start: CGFloat, to end: CGFloat, width: CGFloat, color c: NSColor) {
    let p = NSBezierPath()
    p.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    p.lineWidth = width; p.lineCapStyle = .round
    c.setStroke(); p.stroke()
}
arc(from: 90, to: 90 - 359.9, width: 70, color: color(0x3F3F46))
cg.saveGState()
cg.setShadow(offset: .zero, blur: 40, color: color(0xFF6B6B, 0.55).cgColor)
arc(from: 90, to: 90 - 252, width: 70, color: color(0xFF6B6B))   // 70 % of the ring
cg.restoreGState()

// Play-ish centre: two small dots like a "focus / break" indicator.
color(0xFAFAFA).setFill()
let tri = NSBezierPath()
tri.move(to: NSPoint(x: 466, y: 590)); tri.line(to: NSPoint(x: 466, y: 434)); tri.line(to: NSPoint(x: 602, y: 512)); tri.close()
tri.lineJoinStyle = .round; tri.lineWidth = 24
tri.fill(); color(0xFAFAFA).setStroke(); tri.stroke()

NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
let work = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("focusflow-icon.iconset")
try? FileManager.default.removeItem(at: work)
try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let master = work.deletingLastPathComponent().appendingPathComponent("focusflow-icon-1024.png")
try! png.write(to: master)
let sizes: [(String, Int)] = [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                              ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)]
for (name, px) in sizes {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    p.arguments = ["-z", "\(px)", "\(px)", master.path, "--out", work.appendingPathComponent("icon_\(name).png").path]
    p.standardOutput = FileHandle.nullDevice
    try! p.run(); p.waitUntilExit()
}
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns")
let ic = Process(); ic.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
ic.arguments = ["-c", "icns", work.path, "-o", out.path]
try! ic.run(); ic.waitUntilExit()
try? FileManager.default.copyItem(at: master, to: URL(fileURLWithPath: "Resources/AppIcon-preview.png").standardized.deletingLastPathComponent().appendingPathComponent("AppIcon-preview.png"))
print("wrote \(out.path), status \(ic.terminationStatus)")
