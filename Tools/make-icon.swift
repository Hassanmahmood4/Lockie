// Draws the LockWidg app icon: a frosted glass clock on a night sky.
//
// Run from the project folder:
//   swift Tools/make-icon.swift
// It writes every size macOS needs into
//   LockWidg/Assets.xcassets/AppIcon.appiconset/

import AppKit
import CoreGraphics
import Foundation

let canvas: CGFloat = 1024
// Apple's macOS icon grid: the shape is 824 points wide with 100 of margin.
let shapeRect = CGRect(x: 100, y: 100, width: 824, height: 824)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// The macOS rounded square: Apple's grid uses a corner radius of about
/// 22.4% of the shape's width.
func iconShape(in rect: CGRect) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: rect.width * 0.2237, cornerHeight: rect.height * 0.2237, transform: nil)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
}

func drawIcon(_ ctx: CGContext) {
    let shape = iconShape(in: shapeRect)

    // Soft shadow under the whole icon.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x1A2260))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Night sky: deep blue at the top to violet at the bottom.
    ctx.drawLinearGradient(
        gradient([color(0x0E1A4F), color(0x26256E), color(0x4B2B83)], [0, 0.55, 1]),
        start: CGPoint(x: 512, y: shapeRect.maxY),
        end: CGPoint(x: 512, y: shapeRect.minY),
        options: []
    )

    // A few faint stars.
    let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (230, 800, 4, 0.7), (300, 860, 2.5, 0.5), (780, 820, 3.5, 0.65), (840, 720, 2.5, 0.45),
        (190, 640, 2.5, 0.4), (700, 880, 2, 0.4), (860, 300, 2.5, 0.35), (170, 260, 2, 0.3),
        (420, 870, 2, 0.35), (880, 520, 2, 0.3),
    ]
    for (x, y, r, a) in stars {
        ctx.setFillColor(color(0xFFFFFF, a))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    let centre = CGPoint(x: 512, y: 500)
    let radius: CGFloat = 270

    // Glow behind the clock.
    ctx.drawRadialGradient(
        gradient([color(0x9C8CFF, 0.55), color(0x6A5BD6, 0.18), color(0x6A5BD6, 0)], [0, 0.55, 1]),
        startCenter: centre, startRadius: 0,
        endCenter: centre, endRadius: radius * 1.65,
        options: []
    )

    // Frosted glass face.
    let face = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: color(0x0A0830, 0.45))
    ctx.addEllipse(in: face)
    ctx.setFillColor(color(0xFFFFFF, 0.16))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: face)
    ctx.clip()
    // Lighter at the top, as glass catches light from above.
    ctx.drawLinearGradient(
        gradient([color(0xFFFFFF, 0.30), color(0xFFFFFF, 0.06)], [0, 1]),
        start: CGPoint(x: centre.x, y: face.maxY),
        end: CGPoint(x: centre.x, y: face.minY),
        options: []
    )
    // Shine at the top left.
    ctx.drawRadialGradient(
        gradient([color(0xFFFFFF, 0.38), color(0xFFFFFF, 0)], [0, 1]),
        startCenter: CGPoint(x: centre.x - 110, y: centre.y + 150), startRadius: 0,
        endCenter: CGPoint(x: centre.x - 110, y: centre.y + 150), endRadius: 230,
        options: []
    )
    ctx.restoreGState()

    // Bright rim, strongest at the top.
    ctx.saveGState()
    ctx.setLineWidth(7)
    ctx.addEllipse(in: face.insetBy(dx: 3.5, dy: 3.5))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(
        gradient([color(0xFFFFFF, 0.85), color(0xFFFFFF, 0.15), color(0xFFFFFF, 0.45)], [0, 0.6, 1]),
        start: CGPoint(x: centre.x, y: face.maxY),
        end: CGPoint(x: centre.x, y: face.minY),
        options: []
    )
    ctx.restoreGState()

    // Markers: twelve, longer at 12, 3, 6 and 9.
    ctx.setLineCap(.round)
    for i in 0..<12 {
        let angle = CGFloat(i) / 12 * 2 * .pi
        let quarter = i % 3 == 0
        let outer = radius - 38
        let inner = outer - (quarter ? 46 : 22)
        let dx = sin(angle), dy = cos(angle)
        ctx.setStrokeColor(color(0xFFFFFF, quarter ? 0.95 : 0.7))
        ctx.setLineWidth(quarter ? 14 : 10)
        ctx.move(to: CGPoint(x: centre.x + dx * inner, y: centre.y + dy * inner))
        ctx.addLine(to: CGPoint(x: centre.x + dx * outer, y: centre.y + dy * outer))
        ctx.strokePath()
    }

    // Hands at 10:08.
    func hand(angleDegrees: CGFloat, length: CGFloat, width: CGFloat) {
        let angle = angleDegrees * .pi / 180
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x0A0830, 0.5))
        ctx.setStrokeColor(color(0xFFFFFF))
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.move(to: centre)
        ctx.addLine(to: CGPoint(x: centre.x + sin(angle) * length, y: centre.y + cos(angle) * length))
        ctx.strokePath()
        ctx.restoreGState()
    }
    hand(angleDegrees: 304, length: 132, width: 30)   // hour, just past 10
    hand(angleDegrees: 48, length: 196, width: 20)    // minute, 8 past

    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: centre.x - 20, y: centre.y - 20, width: 40, height: 40))
    ctx.setFillColor(color(0x5B48C8))
    ctx.fillEllipse(in: CGRect(x: centre.x - 8, y: centre.y - 8, width: 16, height: 16))

    ctx.restoreGState()

    // A thin light edge around the icon.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(color(0xFFFFFF, 0.12))
    ctx.setLineWidth(2)
    ctx.strokePath()
    ctx.restoreGState()
}

func render(pixels: Int) -> Data {
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: "LockWidg/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: points * scale).write(to: output.appendingPathComponent(name))
        images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
    }
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))
let catalog: [String: Any] = ["info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted])
    .write(to: output.deletingLastPathComponent().appendingPathComponent("Contents.json"))

print("Wrote \(images.count) icon sizes to \(output.path)")
