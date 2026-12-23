// Draws the LockWidg app icon: a vinyl record with a golden label on solid pink.
//
// Run from the project folder:
//   swift Tools/make-icon.swift
// It writes every size macOS needs into
//   LockWidg/Assets.xcassets/AppIcon.appiconset/
// and the same icon for the menu bar into
//   LockWidg/Assets.xcassets/MenuBarIcon.imageset/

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

    // Solid pink background, with a soft shadow under the whole icon.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x5A0A2A, 0.25))
    ctx.addPath(shape)
    ctx.setFillColor(color(0xF2477E))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    let centre = CGPoint(x: 512, y: 512)
    let radius: CGFloat = 330
    let disc = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)

    // The record, slightly raised.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 36, color: color(0x5A0A2A, 0.5))
    ctx.setFillColor(color(0x17131C))
    ctx.fillEllipse(in: disc)
    ctx.restoreGState()

    // Grooves.
    ctx.setLineWidth(3)
    for r in stride(from: CGFloat(134), to: radius - 14, by: 20) {
        ctx.setStrokeColor(color(0xFFFFFF, 0.07))
        ctx.strokeEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2))
    }

    // Two soft sheens across the vinyl, opposite each other.
    ctx.saveGState()
    ctx.addEllipse(in: disc)
    ctx.clip()
    ctx.translateBy(x: centre.x, y: centre.y)
    ctx.rotate(by: 0.6)
    let sheen = gradient(
        [color(0xFFFFFF, 0), color(0xFFFFFF, 0.16), color(0xFFFFFF, 0)],
        [0.36, 0.5, 0.64]
    )
    ctx.drawLinearGradient(sheen, start: CGPoint(x: -radius, y: 0), end: CGPoint(x: radius, y: 0), options: [])
    ctx.restoreGState()

    // A thin light rim.
    ctx.setStrokeColor(color(0xFFFFFF, 0.12))
    ctx.setLineWidth(3)
    ctx.strokeEllipse(in: disc.insetBy(dx: 1.5, dy: 1.5))

    // Golden centre label.
    let labelRadius: CGFloat = 118
    let label = CGRect(x: centre.x - labelRadius, y: centre.y - labelRadius, width: labelRadius * 2, height: labelRadius * 2)
    ctx.saveGState()
    ctx.addEllipse(in: label)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient([color(0xFFD45C), color(0xFF9A3D)], [0, 1]),
        start: CGPoint(x: centre.x, y: label.maxY),
        end: CGPoint(x: centre.x, y: label.minY),
        options: []
    )
    ctx.restoreGState()
    ctx.setStrokeColor(color(0x000000, 0.12))
    ctx.setLineWidth(3)
    ctx.strokeEllipse(in: label.insetBy(dx: 1.5, dy: 1.5))

    // Spindle hole.
    ctx.setFillColor(color(0x17131C))
    ctx.fillEllipse(in: CGRect(x: centre.x - 16, y: centre.y - 16, width: 32, height: 32))

    ctx.restoreGState()
}

/// `area` is the part of the 1024-point canvas that fills the image.
func render(pixels: Int, area: CGRect = CGRect(x: 0, y: 0, width: canvas, height: canvas)) -> Data {
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    ctx.scaleBy(x: CGFloat(pixels) / area.width, y: CGFloat(pixels) / area.height)
    ctx.translateBy(x: -area.minX, y: -area.minY)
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

// The menu bar icon: 18 points, with half a point of margin instead of the
// Dock icon's wide one. It keeps its colours, so it is not a template image.
let menuBar = output.deletingLastPathComponent().appendingPathComponent("MenuBarIcon.imageset", isDirectory: true)
try FileManager.default.createDirectory(at: menuBar, withIntermediateDirectories: true)
let menuBarMargin = shapeRect.width / 17 * 0.5
var menuBarImages: [[String: String]] = []
for scale in [1, 2] {
    let name = "menubar\(scale == 2 ? "@2x" : "").png"
    try render(pixels: 18 * scale, area: shapeRect.insetBy(dx: -menuBarMargin, dy: -menuBarMargin))
        .write(to: menuBar.appendingPathComponent(name))
    menuBarImages.append(["filename": name, "idiom": "mac", "scale": "\(scale)x"])
}
let menuBarContents: [String: Any] = [
    "images": menuBarImages,
    "info": ["author": "xcode", "version": 1],
    "properties": ["template-rendering-intent": "original"],
]
try JSONSerialization.data(withJSONObject: menuBarContents, options: [.prettyPrinted, .sortedKeys])
    .write(to: menuBar.appendingPathComponent("Contents.json"))

print("Wrote \(images.count) icon sizes to \(output.path)")
