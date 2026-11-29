// Draws the WebBlocker app icon and writes an .iconset directory.
// Usage: swift Scripts/generate-icon.swift build/AppIcon.iconset
//        iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: generate-icon.swift <output.iconset>\n".utf8))
    exit(1)
}
let outputDirectory = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let indigo = NSColor(srgbRed: 0.36, green: 0.36, blue: 0.86, alpha: 1)
let violet = NSColor(srgbRed: 0.55, green: 0.31, blue: 0.85, alpha: 1)

/// Shield outline inside `rect` (AppKit coordinates, y grows upwards).
func shieldPath(in rect: NSRect) -> NSBezierPath {
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }
    let path = NSBezierPath()
    path.move(to: point(0.5, 1.0))
    path.curve(to: point(1.0, 0.84), controlPoint1: point(0.68, 0.93), controlPoint2: point(0.86, 0.87))
    path.line(to: point(1.0, 0.52))
    path.curve(to: point(0.5, 0.0), controlPoint1: point(1.0, 0.24), controlPoint2: point(0.78, 0.07))
    path.curve(to: point(0.0, 0.52), controlPoint1: point(0.22, 0.07), controlPoint2: point(0.0, 0.24))
    path.line(to: point(0.0, 0.84))
    path.curve(to: point(0.5, 1.0), controlPoint1: point(0.14, 0.87), controlPoint2: point(0.32, 0.93))
    path.close()
    return path
}

/// Draws the icon on a 1024 × 1024 canvas.
func drawIcon() {
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let background = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    indigo.setFill()
    background.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: indigo, ending: violet)?.draw(in: background, angle: -50)

    // Soft highlight on the upper half.
    NSGraphicsContext.saveGraphicsState()
    background.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.18), NSColor.white.withAlphaComponent(0)])?
        .draw(in: NSRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // White shield.
    let shieldRect = NSRect(x: 512 - 235, y: 512 - 285, width: 470, height: 560)
    let shield = shieldPath(in: shieldRect)
    NSGraphicsContext.saveGraphicsState()
    let shieldShadow = NSShadow()
    shieldShadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shieldShadow.shadowBlurRadius = 18
    shieldShadow.shadowOffset = NSSize(width: 0, height: -8)
    shieldShadow.set()
    NSColor.white.setFill()
    shield.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Focus target inside the shield.
    let center = NSPoint(x: 512, y: shieldRect.minY + shieldRect.height * 0.53)
    let ringRadius: CGFloat = 112
    let ring = NSBezierPath(ovalIn: NSRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2))
    ring.lineWidth = 42
    indigo.blended(withFraction: 0.35, of: violet)?.setStroke()
    ring.stroke()

    let dotRadius: CGFloat = 40
    let dot = NSBezierPath(ovalIn: NSRect(x: center.x - dotRadius, y: center.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
    violet.setFill()
    dot.fill()
}

func renderPNG(pixels: Int) -> Data {
    guard let representation = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { fatalError("Could not create bitmap") }
    representation.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
    NSGraphicsContext.current?.imageInterpolation = .high
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(pixels) / 1024)
    transform.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = representation.representation(using: .png, properties: [:]) else { fatalError("PNG encoding failed") }
    return data
}

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for variant in variants {
    try renderPNG(pixels: variant.pixels).write(to: outputDirectory.appendingPathComponent("\(variant.name).png"))
}
print("Wrote \(variants.count) images to \(outputDirectory.path)")
