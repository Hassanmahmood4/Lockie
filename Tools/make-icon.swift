// Draws the LockWidg app icon: a glossy yellow music note on soft pastel pink.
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

/// A beamed pair of music notes, merged into one clean shape.
func notePath() -> CGPath {
    let stem: CGFloat = 40
    let leftX: CGFloat = 384, rightX: CGFloat = 664
    let leftTop: CGFloat = 748, rightTop: CGFloat = 804
    let leftBase: CGFloat = 352, rightBase: CGFloat = 408
    let beam: CGFloat = 96

    var parts: [CGPath] = []

    // Heads: tilted ovals whose right edge meets the stem.
    for (stemX, baseY) in [(leftX, leftBase), (rightX, rightBase)] {
        let w: CGFloat = 172, h: CGFloat = 124
        let t = CGAffineTransform(translationX: stemX + stem / 2 - w / 2 + 8, y: baseY).rotated(by: -0.42)
        parts.append(CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: [t]))
    }

    // Stems.
    // Each starts inside its head and ends inside the beam, so no corner pokes out.
    for (x, base, top) in [(leftX, leftBase, leftTop), (rightX, rightBase, rightTop)] {
        let bottom = base + 12, end = top - beam / 2
        parts.append(CGPath(rect: CGRect(x: x - stem / 2, y: bottom, width: stem, height: end - bottom), transform: nil))
    }

    // Beam: a slanted band over both stems, with softly rounded corners.
    let band = CGMutablePath()
    band.move(to: CGPoint(x: leftX - stem / 2, y: leftTop))
    band.addLine(to: CGPoint(x: rightX + stem / 2, y: rightTop))
    band.addLine(to: CGPoint(x: rightX + stem / 2, y: rightTop - beam))
    band.addLine(to: CGPoint(x: leftX - stem / 2, y: leftTop - beam))
    band.closeSubpath()
    parts.append(band)

    // Merge, then grow the outline evenly so every corner is softly rounded.
    let merged = parts.dropFirst().reduce(parts[0]) { $0.union($1) }
    return merged.union(merged.copy(strokingWithWidth: 14, lineCap: .round, lineJoin: .round, miterLimit: 1))
}

func drawIcon(_ ctx: CGContext) {
    let shape = iconShape(in: shapeRect)

    // Soft shadow under the whole icon.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x6B2340, 0.22))
    ctx.addPath(shape)
    ctx.setFillColor(color(0xF8C8D8))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Soft pastel pink, a touch lighter at the top.
    ctx.drawLinearGradient(
        gradient([color(0xFFDDE8), color(0xFBC4D6), color(0xF5AFC7)], [0, 0.55, 1]),
        start: CGPoint(x: 512, y: shapeRect.maxY),
        end: CGPoint(x: 512, y: shapeRect.minY),
        options: []
    )
    // Gentle light from the top left.
    ctx.drawRadialGradient(
        gradient([color(0xFFFFFF, 0.45), color(0xFFFFFF, 0)], [0, 1]),
        startCenter: CGPoint(x: 330, y: 800), startRadius: 0,
        endCenter: CGPoint(x: 330, y: 800), endRadius: 560,
        options: []
    )

    let note = notePath()

    // Soft shadow under the note, so it looks slightly raised.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: color(0xB0406E, 0.38))
    ctx.addPath(note)
    ctx.setFillColor(color(0xFFC21F))
    ctx.fillPath()
    ctx.restoreGState()

    // Glossy yellow: warm gold at the bottom, bright at the top.
    ctx.saveGState()
    ctx.addPath(note)
    ctx.clip()
    let box = note.boundingBoxOfPath
    ctx.drawLinearGradient(
        gradient([color(0xFFE45C), color(0xFFC72C), color(0xF5A30F)], [0, 0.5, 1]),
        start: CGPoint(x: box.midX, y: box.maxY),
        end: CGPoint(x: box.midX, y: box.minY),
        options: []
    )
    // Highlight across the upper part.
    ctx.drawRadialGradient(
        gradient([color(0xFFFFFF, 0.55), color(0xFFFFFF, 0)], [0, 1]),
        startCenter: CGPoint(x: box.minX + box.width * 0.35, y: box.maxY - 40), startRadius: 0,
        endCenter: CGPoint(x: box.minX + box.width * 0.35, y: box.maxY - 40), endRadius: 260,
        options: []
    )
    ctx.restoreGState()

    // A fine light edge on the note.
    ctx.saveGState()
    ctx.addPath(note)
    ctx.setStrokeColor(color(0xFFF3B0, 0.6))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()

    // A thin light edge around the icon.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(color(0xFFFFFF, 0.35))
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
