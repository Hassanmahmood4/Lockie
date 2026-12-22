import AppKit
import CoreText
import SwiftUI

/// A clock outline in design points, top-left at the origin.
struct ClockGlyphs: Sendable {
    var path: Path
    var size: CGSize

    static let empty = ClockGlyphs(path: Path(), size: .zero)

    /// Scales down to fit `maxHeight`, keeping proportions.
    func fitting(maxHeight: CGFloat) -> ClockGlyphs {
        guard size.height > maxHeight, size.height > 0 else { return self }
        let factor = maxHeight / size.height
        return ClockGlyphs(
            path: path.applying(CGAffineTransform(scaleX: factor, y: factor)),
            size: CGSize(width: size.width * factor, height: size.height * factor)
        )
    }
}

/// Draws ClockGlyphs at any scale, so glass can take its exact shape.
struct GlyphShape: Shape {
    let glyphs: ClockGlyphs

    func path(in rect: CGRect) -> Path {
        guard glyphs.size.width > 0, glyphs.size.height > 0 else { return Path() }
        let transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / glyphs.size.width, y: rect.height / glyphs.size.height)
        return glyphs.path.applying(transform)
    }
}

/// Builds the clock outline for any style.
enum ClockGlyphBuilder {
    /// Used for layout, so the clock does not shift as the digits change.
    static let referenceDate: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = 10
        components.minute = 8
        return Calendar(identifier: .gregorian).date(from: components) ?? .now
    }()

    static func glyphs(for date: Date, settings: ClockSettings, maxHeight: CGFloat, uses24Hour: Bool = ClockTime.uses24Hour) -> ClockGlyphs {
        let size = CGFloat(settings.size)
        let (hours, minutes) = ClockTime.parts(of: date, uses24Hour: uses24Hour)

        switch settings.style {
        case .stretch:
            let numerals = StretchNumerals(
                size: size,
                heightFactor: CGFloat(settings.height),
                thickness: CGFloat(settings.thickness),
                maxTotalHeight: maxHeight
            )
            let outline = numerals.outline(for: "\(hours):\(minutes)")
            return ClockGlyphs(path: Path(outline.path), size: outline.size)

        case .dial:
            return DialClock.glyphs(for: date, diameter: size * 1.15).fitting(maxHeight: maxHeight)

        case .stack:
            let font = Self.font(for: .stack, size: size)
            let top = textGlyphs(hours, font: font)
            let bottom = textGlyphs(minutes, font: font)
            let spacing = size * 0.1
            let width = max(top.size.width, bottom.size.width)
            var path = Path()
            path.addPath(top.path, transform: CGAffineTransform(translationX: (width - top.size.width) / 2, y: 0))
            path.addPath(bottom.path, transform: CGAffineTransform(
                translationX: (width - bottom.size.width) / 2,
                y: top.size.height + spacing
            ))
            return ClockGlyphs(
                path: path,
                size: CGSize(width: width, height: top.size.height + spacing + bottom.size.height)
            ).fitting(maxHeight: maxHeight)

        case .standard:
            // Like the Mac's own lock screen clock: proportional digits,
            // set a little tighter than text.
            return textGlyphs("\(hours):\(minutes)", font: Self.font(for: .standard, size: size), tracking: -0.025 * size)
                .fitting(maxHeight: maxHeight)

        case .serif, .tall, .quiet:
            return textGlyphs("\(hours):\(minutes)", font: Self.font(for: settings.style, size: size))
                .fitting(maxHeight: maxHeight)
        }
    }

    /// The system font for each style, with even-width digits.
    static func font(for style: ClockStyle, size: CGFloat) -> NSFont {
        let base: NSFont
        switch style {
        case .serif:
            let regular = NSFont.systemFont(ofSize: size, weight: .medium)
            base = regular.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? regular
        case .tall:
            base = NSFont.systemFont(ofSize: size, weight: .heavy, width: .compressed)
        case .quiet:
            base = NSFont.systemFont(ofSize: size, weight: .ultraLight)
        case .stack:
            base = NSFont.systemFont(ofSize: size, weight: .bold)
        case .standard:
            // Proportional digits, as the system clock uses.
            return NSFont.systemFont(ofSize: size, weight: .semibold)
        case .stretch, .dial:
            base = NSFont.systemFont(ofSize: size, weight: .semibold)
        }
        let monospaced = base.fontDescriptor.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
            ]],
        ])
        return NSFont(descriptor: monospaced, size: size) ?? base
    }

    /// Glyph outlines from Core Text, trimmed to their ink.
    static func textGlyphs(_ text: String, font: NSFont, tracking: CGFloat = 0) -> ClockGlyphs {
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .kern: tracking])
        let line = CTLineCreateWithAttributedString(attributed)
        let combined = CGMutablePath()

        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        for run in runs {
            // Core Text may substitute a font for some characters.
            let attributes = CTRunGetAttributes(run)
            let value = CFDictionaryGetValue(attributes, Unmanaged.passUnretained(kCTFontAttributeName).toOpaque())
            let runFont = value.map { Unmanaged<CTFont>.fromOpaque($0).takeUnretainedValue() } ?? (font as CTFont)
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for index in 0..<count {
                var transform = CGAffineTransform(translationX: positions[index].x, y: positions[index].y)
                if let glyphPath = CTFontCreatePathForGlyph(runFont, glyphs[index], &transform) {
                    combined.addPath(glyphPath)
                }
            }
        }

        // Flip to y down and move the ink to the origin.
        let bounds = combined.boundingBoxOfPath
        guard !bounds.isNull, bounds.width > 0 else { return .empty }
        let flip = CGAffineTransform(translationX: -bounds.minX, y: bounds.maxY).scaledBy(x: 1, y: -1)
        return ClockGlyphs(path: Path(combined).applying(flip), size: bounds.size)
    }
}
