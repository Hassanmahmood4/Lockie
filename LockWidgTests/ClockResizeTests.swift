import CoreGraphics
import Testing
@testable import LockWidg

struct ClockResizeTests {
    @Test func sidewaysDragWidensByTwicePerPoint() {
        var start = ClockSettings(size: 160)
        start.style = .standard
        let startSize = CGSize(width: 400, height: 115)
        // 20 points right makes the clock 40 wider: 440 / 400 = 1.1.
        let result = ClockResize.resized(start, startSize: startSize, translation: CGSize(width: 20, height: 0), layout: .compact)
        #expect(abs(result.size - 176) < 0.001)
    }

    @Test func verticalDragIgnoredExceptStretch() {
        var start = ClockSettings(size: 160)
        start.style = .serif
        let result = ClockResize.resized(start, startSize: CGSize(width: 400, height: 115), translation: CGSize(width: 0, height: 80), layout: .compact)
        #expect(result == start)
    }

    @Test func stretchVerticalDragChangesHeightOnly() {
        var start = ClockSettings(size: 160)
        start.style = .stretch
        start.height = 1
        let numerals = StretchNumerals(size: 160, heightFactor: 1, thickness: CGFloat(start.thickness), maxTotalHeight: ClockSettings.compactMaxHeight)
        let startSize = CGSize(width: 300, height: numerals.height + numerals.lineThickness)
        let result = ClockResize.resized(start, startSize: startSize, translation: CGSize(width: 0, height: 0.72 * 160 * 0.5), layout: .compact)
        #expect(result.size == start.size)
        #expect(abs(result.height - 1.5) < 0.001)
    }

    @Test func clampsToRanges() {
        let start = ClockSettings(size: 160)
        let big = ClockResize.resized(start, startSize: CGSize(width: 400, height: 115), translation: CGSize(width: 2000, height: 0), layout: .compact)
        #expect(big.size == 300)
        let small = ClockResize.resized(start, startSize: CGSize(width: 400, height: 115), translation: CGSize(width: -2000, height: 0), layout: .full)
        #expect(small.size == 100)
    }

    @Test func arrowKeys() {
        var settings = ClockSettings(size: 160)
        #expect(ClockResize.stepped(settings, key: .right, layout: .compact).size == 162)
        #expect(ClockResize.stepped(settings, key: .left, layout: .compact).size == 158)
        settings.style = .stretch
        settings.height = 2
        let taller = ClockResize.stepped(settings, key: .down, layout: .compact)
        #expect(abs(taller.height - 2.05) < 0.0001)
        #expect(taller.size == 160)
    }
}
