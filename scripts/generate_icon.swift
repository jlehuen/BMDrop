import AppKit
import Foundation

/// Generates a modern macOS 1024x1024 app icon PNG for BMDrop (gradient squircle + bookmark droplet).
let outputPath = CommandLine.arguments.dropFirst().first ?? "AppIcon_1024.png"
let size = CGSize(width: 1024, height: 1024)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let rect = NSRect(origin: .zero, size: size)
let insetRect = rect.insetBy(dx: 92, dy: 92)
let squircle = NSBezierPath(roundedRect: insetRect, xRadius: 196, yRadius: 196)

// Soft drop shadow
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
shadow.shadowBlurRadius = 36
shadow.shadowOffset = NSSize(width: 0, height: -18)
shadow.set()

NSColor(calibratedRed: 0.10, green: 0.24, blue: 0.62, alpha: 1.0).setFill()
squircle.fill()

// Clear shadow for gradient fill
NSShadow().set()
squircle.addClip()

let bgGradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.22, green: 0.56, blue: 0.98, alpha: 1.0),
    NSColor(calibratedRed: 0.15, green: 0.36, blue: 0.88, alpha: 1.0),
    NSColor(calibratedRed: 0.20, green: 0.16, blue: 0.66, alpha: 1.0)
])!
bgGradient.draw(in: insetRect, angle: -55)

// Subtle top highlight glow
let glow = NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.28),
    NSColor.white.withAlphaComponent(0.0)
])!
glow.draw(
    fromCenter: NSPoint(x: 512, y: 860),
    radius: 20,
    toCenter: NSPoint(x: 512, y: 600),
    radius: 440,
    options: []
)

// Stylized bookmark ribbon in crisp translucent white
let bmPath = NSBezierPath()
let left: CGFloat = 352
let right: CGFloat = 672
let top: CGFloat = 755
let bottom: CGFloat = 275
let notchY: CGFloat = 395
let corner: CGFloat = 46

bmPath.move(to: NSPoint(x: left + corner, y: top))
bmPath.line(to: NSPoint(x: right - corner, y: top))
bmPath.curve(to: NSPoint(x: right, y: top - corner), controlPoint1: NSPoint(x: right, y: top), controlPoint2: NSPoint(x: right, y: top))
bmPath.line(to: NSPoint(x: right, y: bottom + 22))
bmPath.curve(to: NSPoint(x: right - 26, y: bottom + 6), controlPoint1: NSPoint(x: right, y: bottom), controlPoint2: NSPoint(x: right - 12, y: bottom))
bmPath.line(to: NSPoint(x: 512, y: notchY))
bmPath.line(to: NSPoint(x: left + 26, y: bottom + 6))
bmPath.curve(to: NSPoint(x: left, y: bottom + 22), controlPoint1: NSPoint(x: left + 12, y: bottom), controlPoint2: NSPoint(x: left, y: bottom))
bmPath.line(to: NSPoint(x: left, y: top - corner))
bmPath.curve(to: NSPoint(x: left + corner, y: top), controlPoint1: NSPoint(x: left, y: top), controlPoint2: NSPoint(x: left, y: top))
bmPath.close()

let bmShadow = NSShadow()
bmShadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
bmShadow.shadowBlurRadius = 24
bmShadow.shadowOffset = NSSize(width: 0, height: -10)
bmShadow.set()

NSColor.white.withAlphaComponent(0.95).setFill()
bmPath.fill()

// Small droplet accent in the center of the bookmark
NSShadow().set()
let dropPath = NSBezierPath()
let cx: CGFloat = 512
let cy: CGFloat = 570
dropPath.move(to: NSPoint(x: cx, y: cy + 88))
dropPath.curve(
    to: NSPoint(x: cx + 62, y: cy - 18),
    controlPoint1: NSPoint(x: cx + 18, y: cy + 52),
    controlPoint2: NSPoint(x: cx + 62, y: cy + 18)
)
dropPath.curve(
    to: NSPoint(x: cx, y: cy - 82),
    controlPoint1: NSPoint(x: cx + 62, y: cy - 56),
    controlPoint2: NSPoint(x: cx + 34, y: cy - 82)
)
dropPath.curve(
    to: NSPoint(x: cx - 62, y: cy - 18),
    controlPoint1: NSPoint(x: cx - 34, y: cy - 82),
    controlPoint2: NSPoint(x: cx - 62, y: cy - 56)
)
dropPath.curve(
    to: NSPoint(x: cx, y: cy + 88),
    controlPoint1: NSPoint(x: cx - 62, y: cy + 18),
    controlPoint2: NSPoint(x: cx - 18, y: cy + 52)
)
dropPath.close()

let dropGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.22, green: 0.56, blue: 0.98, alpha: 1.0),
    NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.84, alpha: 1.0)
])!
dropGrad.draw(in: dropPath, angle: -90)

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outputPath))
print("Generated icon PNG at \(outputPath)")
