import CoreGraphics
import Foundation
import Testing
@testable import LockWidg

struct StretchNumeralsTests {
    /// Smallest: full view minimum size, height factor 1, thickness 0.
    static let smallest = StretchNumerals(size: 100, heightFactor: 1, thickness: 0, maxTotalHeight: 300)
    /// Largest: compact maximum size, height factor 3, thickness 100.
    static let largest = StretchNumerals(size: 300, heightFactor: 3, thickness: 100, maxTotalHeight: 386)

    private static func approx(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.01) -> Bool {
        abs(a - b) <= tolerance
    }

    @Test func formulasAtSmallest() {
        let n = Self.smallest
        #expect(true == Self.approx(n.digitWidth, 36))
        #expect(true == Self.approx(n.height, 72))
        #expect(true == Self.approx(n.lineThickness, 36 * 0.13))
        #expect(true == Self.approx(n.gap, 36 * 0.13 + 0.26 * 36))
        #expect(true == Self.approx(n.radiusX, 18))
        #expect(true == Self.approx(n.radiusY, 18))
        #expect(n.boxWidth(of: 1) == n.digitWidth / 2)
    }

    @Test func formulasAtLargestAreClamped() {
        let n = Self.largest
        let thickness = 108 * (0.13 + 0.36)
        #expect(true == Self.approx(n.digitWidth, 108))
        #expect(true == Self.approx(n.lineThickness, thickness))
        // 0.72 x 300 x 3 = 648 would exceed 386, so the height is clamped.
        #expect(true == Self.approx(n.totalHeight, 386))
        #expect(true == Self.approx(n.height, 386 - thickness))
        #expect(true == Self.approx(n.radiusY, 54))
    }

    @Test func fullViewClampsTo300() {
        let n = StretchNumerals(size: 220, heightFactor: 3, thickness: 50, maxTotalHeight: 300)
        #expect(true == Self.approx(n.totalHeight, 300))
    }

    @Test func verticalRadiusIsQuarterHeightWhenShort() {
        // Height 0.72 x 200 = 144; quarter is 36, half the width is 36.
        let n = StretchNumerals(size: 200, heightFactor: 1, thickness: 0, maxTotalHeight: 386)
        #expect(true == Self.approx(n.radiusY, min(n.radiusX, n.height / 4)))
    }

    @Test(arguments: 0...9)
    func digitFillsItsBoxAtSmallest(digit: Int) {
        checkDigit(digit, numerals: Self.smallest)
    }

    @Test(arguments: 0...9)
    func digitFillsItsBoxAtLargest(digit: Int) {
        checkDigit(digit, numerals: Self.largest)
    }

    /// The stroked digit covers its box plus half the line on every side:
    /// width = box width + thickness, height = height + thickness.
    private func checkDigit(_ digit: Int, numerals n: StretchNumerals) {
        let centre = n.centreLine(for: digit)
        #expect(!centre.isEmpty)
        let stroked = centre.copy(strokingWithWidth: n.lineThickness, lineCap: .round, lineJoin: .round, miterLimit: 10)
        let bounds = stroked.boundingBoxOfPath

        #expect(bounds.minX.isFinite && bounds.maxY.isFinite)
        let widthMatches = Self.approx(bounds.width, n.boxWidth(of: digit) + n.lineThickness, tolerance: 0.5)
        let heightMatches = Self.approx(bounds.height, n.height + n.lineThickness, tolerance: 0.5)
        #expect(widthMatches, "digit \(digit) width \(bounds.width)")
        #expect(heightMatches, "digit \(digit) height \(bounds.height)")
        #expect(true == Self.approx(bounds.minX, -n.lineThickness / 2, tolerance: 0.5))
        #expect(true == Self.approx(bounds.minY, -n.lineThickness / 2, tolerance: 0.5))
    }

    @Test func wholeClockLayout() {
        let n = Self.smallest
        let outline = n.outline(for: "10:08")
        // Boxes: 1 (half), 0, colon (none), 0, 8; four gaps; half a line each side.
        let expected = n.digitWidth / 2 + 3 * n.digitWidth + 4 * n.gap + n.lineThickness
        #expect(true == Self.approx(outline.size.width, expected))
        #expect(true == Self.approx(outline.size.height, n.totalHeight))
        let bounds = outline.path.boundingBoxOfPath
        #expect(true == Self.approx(bounds.width, expected, tolerance: 0.5))
        #expect(true == Self.approx(bounds.height, n.totalHeight, tolerance: 0.5))
    }
}

struct ClockSettingsTests {
    @Test func clampsToEachViewsRange() {
        var settings = ClockSettings(size: 500)
        settings.height = 9
        settings.thickness = -5
        settings.frost = 150
        let compact = settings.clamped(for: .compact)
        #expect(compact.size == 300)
        #expect(compact.height == 3)
        #expect(compact.thickness == 0)
        #expect(compact.frost == 100)
        #expect(settings.clamped(for: .full).size == 220)
        #expect(ClockSettings(size: 10).clamped(for: .compact).size == 110)
        #expect(ClockSettings(size: 10).clamped(for: .full).size == 100)
    }

    @Test func decodesOldDataWithMissingKeys() throws {
        let data = Data(#"{"style":"serif","size":180}"#.utf8)
        let settings = try JSONDecoder().decode(ClockSettings.self, from: data)
        #expect(settings.style == .serif)
        #expect(settings.size == 180)
        #expect(settings.material == .glass)
        #expect(settings.showsBattery)
    }

    @Test func unknownStyleFallsBack() throws {
        let data = Data(#"{"style":"neon","size":180}"#.utf8)
        let settings = try JSONDecoder().decode(ClockSettings.self, from: data)
        #expect(settings.style == .standard)
    }

    @Test func roundTrips() throws {
        var settings = ClockSettings.fullDefault
        settings.style = .stretch
        settings.color = .lilac
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ClockSettings.self, from: data) == settings)
    }

    @MainActor
    @Test func settingsPersist() {
        let defaults = UserDefaults(suiteName: "ClockSettingsTests-\(UUID().uuidString)")!
        let first = AppSettings(defaults: defaults)
        var clock = first.compactClock
        clock.style = .dial
        first.setClock(clock, for: .compact)
        #expect(AppSettings(defaults: defaults).compactClock.style == .dial)
        first.resetClock(for: .compact)
        #expect(AppSettings(defaults: defaults).compactClock == .compactDefault)
    }
}

struct ClockTimeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: minute))!
    }

    @Test func twelveHour() {
        #expect(ClockTime.parts(of: date(hour: 19, minute: 5), uses24Hour: false, calendar: calendar) == ("7", "05"))
        #expect(ClockTime.parts(of: date(hour: 0, minute: 0), uses24Hour: false, calendar: calendar) == ("12", "00"))
        #expect(ClockTime.parts(of: date(hour: 12, minute: 30), uses24Hour: false, calendar: calendar) == ("12", "30"))
    }

    @Test func twentyFourHour() {
        #expect(ClockTime.parts(of: date(hour: 19, minute: 5), uses24Hour: true, calendar: calendar) == ("19", "05"))
        #expect(ClockTime.parts(of: date(hour: 0, minute: 9), uses24Hour: true, calendar: calendar) == ("0", "09"))
    }
}

@MainActor
struct ClockGlyphTests {
    @Test(arguments: ClockStyle.allCases)
    func everyStyleProducesAnOutlineWithinItsLimit(style: ClockStyle) {
        var settings = ClockSettings(size: 300)
        settings.style = style
        settings.height = 3
        let glyphs = ClockGlyphBuilder.glyphs(for: ClockGlyphBuilder.referenceDate, settings: settings, maxHeight: 386)
        #expect(!glyphs.path.isEmpty)
        #expect(glyphs.size.width > 0)
        #expect(glyphs.size.height > 0)
        #expect(glyphs.size.height <= 386.5)
    }

    @Test func frostRunsFromClearToNearlySolid() {
        #expect(ClockFace.frostOpacity(0) < 0.1)
        #expect(ClockFace.frostOpacity(100) > 0.9)
        #expect(ClockFace.frostOpacity(100) < 1)
    }
}

struct ArtworkTintTests {
    @Test func tintIsLightAndKeepsHue() throws {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = 200     // red
            pixels[index + 1] = 30
            pixels[index + 2] = 30
            pixels[index + 3] = 255
        }
        let image = try #require(pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        })
        let tint = try #require(ArtworkTint.tint(from: image))
        #expect(tint.red > 0.9)
        #expect(tint.red > tint.green)
        #expect(tint.green > 0.4)
    }
}

struct WallpaperColorTests {
    @Test func wallpaperOnlyInSmallPlayer() {
        #expect(ClockColor.choices(for: .compact).contains(.wallpaper))
        #expect(!ClockColor.choices(for: .full).contains(.wallpaper))
    }

    @Test func savedWallpaperColourDecodes() throws {
        var settings = ClockSettings.compactDefault
        settings.color = .wallpaper
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ClockSettings.self, from: data).color == .wallpaper)
    }
}

struct CustomColorTests {
    @Test func customIsNotAFixedSwatch() {
        #expect(!ClockColor.choices(for: .compact).contains(.custom))
        #expect(!ClockColor.choices(for: .full).contains(.custom))
    }

    @Test func customColourSavesAndLoads() throws {
        var settings = ClockSettings.fullDefault
        settings.color = .custom
        settings.customColor = CustomColor(red: 0.2, green: 0.4, blue: 0.9)
        let decoded = try JSONDecoder().decode(ClockSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.color == .custom)
        #expect(decoded.customColor == settings.customColor)
    }

    @Test func oldSettingsGetTheStandardCustomColour() throws {
        let old = Data(#"{"size":150,"color":"sky"}"#.utf8)
        let decoded = try JSONDecoder().decode(ClockSettings.self, from: old)
        #expect(decoded.customColor == .standard)
        #expect(decoded.color == .sky)
    }

    @Test func valuesAreClamped() {
        let color = CustomColor(red: 1.4, green: -0.2, blue: 0.5)
        #expect(color.red == 1)
        #expect(color.green == 0)
    }
}
