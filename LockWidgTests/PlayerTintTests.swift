import AppKit
import SwiftUI
import Testing
@testable import LockWidg

@MainActor
struct PlayerTintTests {
    private func hsb(_ color: Color) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
        let ns = NSColor(color).usingColorSpace(.sRGB)!
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    @Test func noColourIsWhite() {
        #expect(hsb(PlayerTint.color(from: nil)).s < 0.01)
        #expect(hsb(PlayerTint.color(from: Color(red: 0.8, green: 0.8, blue: 0.81))).s < 0.01)
    }

    @Test func keepsTheCoversHueAndSaturation() {
        let orange = hsb(PlayerTint.color(from: Color(red: 0.95, green: 0.5, blue: 0.1)))
        let source = hsb(Color(red: 0.95, green: 0.5, blue: 0.1))
        #expect(abs(orange.h - source.h) < 0.01)
        #expect(abs(orange.s - source.s) < 0.01)
    }

    @Test func liftsDarkColours() {
        let darkBlue = hsb(PlayerTint.color(from: Color(red: 0.05, green: 0.1, blue: 0.4)))
        #expect(darkBlue.b >= 0.85)
        #expect(abs(darkBlue.h - 0.64) < 0.03)
    }
}

struct ArtworkAccentTests {
    /// A cover made of coloured blocks, each covering a share of the area.
    private func cover(_ blocks: [(NSColor, CGFloat)]) -> CGImage {
        let side = 100
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var y: CGFloat = 0
        for (color, share) in blocks {
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: y, width: CGFloat(side), height: CGFloat(side) * share))
            y += CGFloat(side) * share
        }
        return context.makeImage()!
    }

    private func hue(_ rgb: ArtworkTint.RGB) -> CGFloat {
        NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1).hueComponent
    }

    @Test func largestColourWinsWithoutMixing() throws {
        let rgb = try #require(ArtworkTint.accent(from: cover([
            (NSColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1), 0.6),
            (NSColor(srgbRed: 0.1, green: 0.2, blue: 0.9, alpha: 1), 0.4),
        ])))
        // Red, not the purple an average would give.
        #expect(rgb.red > 0.8 && rgb.blue < 0.2)
    }

    @Test func smallColourOnDarkCoverIsStillFound() throws {
        let rgb = try #require(ArtworkTint.accent(from: cover([
            (NSColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1), 0.8),
            (NSColor(srgbRed: 0.1, green: 0.8, blue: 0.3, alpha: 1), 0.2),
        ])))
        #expect(abs(hue(rgb) - 0.38) < 0.05)
    }

    @Test func blackAndWhiteCoverHasNoAccent() {
        #expect(ArtworkTint.accent(from: cover([
            (.black, 0.5),
            (NSColor(white: 0.9, alpha: 1), 0.5),
        ])) == nil)
    }
}
