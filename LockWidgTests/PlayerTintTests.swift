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

    @Test func noArtworkIsWhite() {
        #expect(hsb(PlayerTint.color(from: nil)).s < 0.01)
    }

    @Test func greyArtworkStaysWhite() {
        #expect(hsb(PlayerTint.color(from: Color(red: 0.8, green: 0.8, blue: 0.82))).s < 0.01)
    }

    @Test func colourfulArtworkKeepsHueAndStaysBright() {
        let green = hsb(PlayerTint.color(from: Color(red: 0.75, green: 0.97, blue: 0.8)))
        #expect(abs(green.h - 0.36) < 0.05)
        #expect(green.s >= 0.45 && green.s <= 0.75)
        #expect(green.b >= 0.95)
    }
}
