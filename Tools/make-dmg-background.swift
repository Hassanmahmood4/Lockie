// Draws the background of the Lockie.dmg window: the gold of the record's
// label, with grooves around the app, an arrow to Applications and a hint for
// the first launch. Tools/make-dmg.sh runs it.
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

func text(_ string: String, size fontSize: CGFloat, weight: NSFont.Weight, centreY: CGFloat) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
        .foregroundColor: ink,
    ]
    let bounds = (string as NSString).size(withAttributes: attributes)
    (string as NSString).draw(
        at: NSPoint(x: (size.width - bounds.width) / 2, y: size.height - centreY - bounds.height / 2),
        withAttributes: attributes
    )
}

func draw() {
    NSGradient(starting: color(0xFFDC78), ending: color(0xFFBE55))!
        .draw(in: NSRect(origin: .zero, size: size), angle: -90)

    // Grooves, fading as they leave the app.
    let app = NSPoint(x: 180, y: 200)
    for radius in stride(from: CGFloat(86), through: 520, by: 14) {
        color(0xB4540A, 0.2 * (1 - radius / 540)).setStroke()
        let ring = NSBezierPath(ovalIn: NSRect(x: app.x - radius, y: app.y - radius, width: radius * 2, height: radius * 2))
        ring.lineWidth = 1.5
        ring.stroke()
    }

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
    text("If macOS blocks Lockie: System Settings > Privacy & Security > Open Anyway", size: 12.5, weight: .medium, centreY: 350)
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
