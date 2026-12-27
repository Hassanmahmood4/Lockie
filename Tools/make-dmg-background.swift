// Draws the background of the Lockie.dmg window: the website's pink,
// an arrow from the app to Applications, and a large record rising from the
// bottom with a hint for the first launch. Tools/make-dmg.sh runs it.
//
//   swift Tools/make-dmg-background.swift <out-1x.png> <out-2x.png>
//
// The layout must match make-dmg.sh: a 660 x 400 point window, with the icons
// centred at (180, 200) and (480, 200) from the top left.

import AppKit

let size = NSSize(width: 660, height: 400)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let ink = color(0x17131C)

func text(_ string: String, size fontSize: CGFloat, weight: NSFont.Weight, color: NSColor = ink, centreY: CGFloat) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
        .foregroundColor: color,
    ]
    let bounds = (string as NSString).size(withAttributes: attributes)
    (string as NSString).draw(
        at: NSPoint(x: (size.width - bounds.width) / 2, y: size.height - centreY - bounds.height / 2),
        withAttributes: attributes
    )
}

/// The vinyl of the app icon. Only its top edge is in the window.
func drawRecord(centre: NSPoint, radius: CGFloat) {
    func circle(_ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
    }

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x5A0A2A, 0.5)
    shadow.shadowBlurRadius = 28
    shadow.set()
    ink.setFill()
    circle(radius).fill()
    NSGraphicsContext.restoreGraphicsState()

    for groove in stride(from: radius - 14, to: radius - 110, by: -9) {
        color(0xFFFFFF, 0.07).setStroke()
        let ring = circle(groove)
        ring.lineWidth = 1.5
        ring.stroke()
    }

    // Light across the vinyl, left of the text.
    NSGraphicsContext.saveGraphicsState()
    circle(radius).addClip()
    NSGradient(colors: [color(0xFFFFFF, 0), color(0xFFFFFF, 0.2), color(0xFFFFFF, 0)])!
        .draw(from: NSPoint(x: 66, y: 62), to: NSPoint(x: 176, y: 22), options: [])
    NSGraphicsContext.restoreGraphicsState()

    color(0xFFFFFF, 0.14).setStroke()
    let rim = circle(radius - 0.75)
    rim.lineWidth = 1.5
    rim.stroke()
}

func draw() {
    color(0xF2477E).setFill()
    NSRect(origin: .zero, size: size).fill()
    drawRecord(centre: NSPoint(x: 330, y: -400), radius: 498)

    text("Drag Lockie into Applications", size: 22, weight: .bold, centreY: 58)

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 280, y: 204))
    arrow.line(to: NSPoint(x: 382, y: 204))
    arrow.move(to: NSPoint(x: 368, y: 218))
    arrow.line(to: NSPoint(x: 382, y: 204))
    arrow.line(to: NSPoint(x: 368, y: 190))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink.setStroke()
    arrow.stroke()

    // Needed for as long as releases are not notarised.
    text("If macOS blocks Lockie, click Open Anyway in", size: 12.5, weight: .medium, color: .white, centreY: 346)
    text("System Settings > Privacy & Security", size: 12.5, weight: .medium, color: .white, centreY: 365)
}

func render(scale: CGFloat, to path: String) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("Usage: make-dmg-background.swift <out-1x.png> <out-2x.png>") }
try render(scale: 1, to: arguments[1])
try render(scale: 2, to: arguments[2])
