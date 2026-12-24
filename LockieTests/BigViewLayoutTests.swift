import CoreGraphics
import Foundation
import Testing
@testable import Lockie

struct BigViewLayoutTests {
    /// A clock like the standard one: date row, then numerals down to `bottom`.
    private func layout(clockBottom: CGFloat = 200, numerals: CGFloat = 320, width: CGFloat = 1440, height: CGFloat = 900, lyrics: CGSize? = nil) -> BigViewLayout {
        BigViewLayout(
            screen: CGSize(width: width, height: height),
            artworkSide: AmbientLayout.artworkSide(clockBottom: clockBottom),
            lyricsSize: lyrics,
            clock: [
                CGRect(x: -345, y: 64, width: 690, height: 26),
                CGRect(x: -numerals / 2, y: 102, width: numerals, height: clockBottom - 102),
            ]
        )
    }

    private func expectClear(_ frames: BigViewLayout.Frames, _ layout: BigViewLayout, _ note: String) {
        #expect(layout.isFree(frames.artwork, avoiding: frames.others(than: .artwork)), "artwork \(note)")
        #expect(layout.isFree(frames.panel, avoiding: frames.others(than: .panel)), "panel \(note)")
        #expect(!frames.artwork.intersects(frames.panel), "overlap \(note)")
        if let lyrics = frames.lyrics { #expect(layout.isFree(lyrics, avoiding: frames.others(than: .lyrics)), "lyrics \(note)") }
    }

    @Test func standardPlacesAreUnchanged() {
        let frames = layout(clockBottom: 200).frames(for: .standard)
        #expect(frames.artwork == CGRect(x: -150, y: 228, width: 300, height: 300))
        #expect(frames.panel == CGRect(x: -170, y: 552, width: 340, height: 164))
    }

    @Test func movesAlongTheGrid() {
        let layout = layout()
        let moved = layout.moving(.artwork, to: CGPoint(x: -407, y: 383), in: .standard)
        #expect(moved.artworkX == -400)
        #expect((moved.artworkBottom - 528).truncatingRemainder(dividingBy: 20) == 0)
        #expect(moved.panelX == 0 && moved.panelTop == 552)
    }

    /// Drags each item across the whole screen and beyond, for small and
    /// large clocks.
    @Test func nothingEverOverlaps() {
        for (bottom, numerals) in [(160.0, 220.0), (250, 420), (402, 520)] {
            for width in [1440.0, 1900] {
                let layout = layout(clockBottom: bottom, numerals: numerals, width: width)
                var placement = BigViewPlacement.standard
                expectClear(layout.frames(for: placement), layout, "standard, clock to \(bottom)")
                for item in [BigViewItem.artwork, .panel, .artwork] {
                    for x in stride(from: -1000.0, through: 1000, by: 125) {
                        for y in stride(from: -100.0, through: 1000, by: 110) {
                            placement = layout.moving(item, to: CGPoint(x: x, y: y), in: placement)
                            expectClear(layout.frames(for: placement), layout, "\(item) to \(x), \(y), clock to \(bottom)")
                        }
                    }
                }
            }
        }
    }

    @Test func canGoDownOverTheLoginItems() {
        let layout = layout(height: 930)
        let panel = layout.frames(for: layout.moving(.panel, to: CGPoint(x: 0, y: 2000), in: .standard)).panel
        #expect(panel.minY > 700)
        #expect(panel.maxY <= 890.5)
        // Then the artwork can take the player's old place.
        let placement = layout.moving(.artwork, to: CGPoint(x: 0, y: 500), in: layout.moving(.panel, to: CGPoint(x: 0, y: 2000), in: .standard))
        #expect(layout.frames(for: placement).artwork.maxY > 600)
    }

    @Test func movingOneLeavesTheOther() {
        let layout = layout()
        let before = layout.frames(for: .standard)
        // Straight onto the player: the artwork stops beside it.
        let after = layout.frames(for: layout.moving(.artwork, to: CGPoint(x: 0, y: 634), in: .standard))
        #expect(after.panel == before.panel)
        expectClear(after, layout, "dropped on the player")
    }

    @Test func canSitSideBySideAndLevel() {
        let layout = layout()
        var placement = layout.moving(.artwork, to: CGPoint(x: -300, y: 480), in: .standard)
        let artwork = layout.frames(for: placement).artwork
        placement = layout.moving(.panel, to: CGPoint(x: 200, y: artwork.midY + 1), in: placement)
        #expect(abs(layout.frames(for: placement).panel.midY - artwork.midY) < 0.01)
    }

    @Test func snapsIntoLineWhenClose() throws {
        // Artwork of 300 and a player of 340: their edges meet between grid places.
        let layout = layout(height: 930)
        let start = layout.moving(.panel, to: CGPoint(x: -400, y: 700), in: .standard)
        let panel = layout.frames(for: start).panel
        for (centre, edge) in [(panel.minX + 150, \CGRect.minX), (panel.maxX - 150, \CGRect.maxX), (panel.midX, \CGRect.midX)] {
            let frames = layout.frames(for: layout.moving(.artwork, to: CGPoint(x: centre + 6, y: 380), in: start))
            #expect(abs(frames.artwork[keyPath: edge] - panel[keyPath: edge]) < 0.01)
            #expect(layout.guides(for: .artwork, in: frames).contains { $0.axis == .vertical && abs($0.position - panel[keyPath: edge]) < 0.01 && $0.span != nil })
            expectClear(frames, layout, "in line at \(centre)")
        }
    }

    @Test func snapsToTheMiddleOfTheScreen() {
        let layout = layout(height: 930)
        let frames = layout.frames(for: layout.moving(.artwork, to: CGPoint(x: -400, y: 460), in: .standard))
        #expect(frames.artwork.midY == 465)
        #expect(layout.guides(for: .artwork, in: frames) == [.init(axis: .horizontal, position: 465, span: nil)])
        // The standard places are centred on the screen and on each other.
        let standard = layout.guides(for: .panel, in: layout.frames(for: .standard))
        #expect(standard.contains(.init(axis: .vertical, position: 0, span: nil)))
        #expect(standard.count == 2)
    }

    /// Snapping must never hold an item in place.
    @Test func arrowKeysAlwaysMoveOn() {
        let layout = layout(height: 930, lyrics: LyricsSettings().boxSize)
        var placement = layout.moving(.artwork, to: CGPoint(x: -500, y: 400), in: .standard)
        var x = layout.frames(for: placement).artwork.midX
        for _ in 0..<15 {
            placement = layout.moving(.artwork, to: CGPoint(x: x + BigViewLayout.grid, y: layout.frames(for: placement).artwork.midY), in: placement)
            let next = layout.frames(for: placement).artwork.midX
            #expect(next > x)
            x = next
        }
    }

    @Test func growingTheClockPushesAsideAndShrinkingBringsBack() {
        let small = layout(clockBottom: 160, numerals: 220)
        // Beside the numerals, level with them.
        let placement = small.moving(.panel, to: CGPoint(x: 340, y: 220), in: .standard)
        let before = small.frames(for: placement)
        let large = layout(clockBottom: 400, numerals: 560)
        let pushed = large.frames(for: placement)
        #expect(pushed.panel != before.panel)
        expectClear(pushed, large, "after the clock grew")
        #expect(small.frames(for: placement) == before)
    }

    @MainActor @Test func placementIsSavedAndReset() throws {
        let name = "BigViewLayoutTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.isViewStandard(for: .full))
        settings.bigViewPlacement.panelX = 200
        #expect(AppSettings(defaults: defaults).bigViewPlacement.panelX == 200)
        #expect(!settings.isViewStandard(for: .full))
        #expect(settings.isViewStandard(for: .compact))
        settings.resetView(for: .full)
        #expect(AppSettings(defaults: defaults).bigViewPlacement == .standard)
    }

    @Test func lyricsStartRightOfTheArtworkAndLevel() throws {
        for size in [16.0, 25, 40] {
            for lines in LyricsSettings.lineCounts {
                var settings = LyricsSettings()
                settings.size = size
                settings.lineCount = lines
                let layout = layout(lyrics: settings.boxSize)
                let frames = layout.frames(for: .standard)
                let lyrics = try #require(frames.lyrics)
                #expect(lyrics.minX >= frames.artwork.maxX + 20)
                #expect(abs(lyrics.midY - frames.artwork.midY) < 1)
                expectClear(frames, layout, "lyrics \(size) x \(lines)")
                // Turning them on moves nothing else.
                #expect(frames.artwork == self.layout().frames(for: .standard).artwork)
            }
        }
    }

    @Test func nothingOverlapsWithLyrics() {
        let layout = layout(clockBottom: 250, numerals: 420, height: 930, lyrics: LyricsSettings().boxSize)
        var placement = BigViewPlacement.standard
        for item in BigViewItem.allCases {
            for x in stride(from: -900.0, through: 900, by: 200) {
                for y in stride(from: 0.0, through: 1000, by: 200) {
                    placement = layout.moving(item, to: CGPoint(x: x, y: y), in: placement)
                    expectClear(layout.frames(for: placement), layout, "\(item) to \(x), \(y)")
                    #expect(layout.frames(for: placement).lyrics != nil)
                }
            }
        }
    }

    @Test func placementsFromBeforeLyricsStillLoad() throws {
        let old = Data(#"{"artworkBottom":708,"panelX":-300,"panelTop":652,"artworkX":200}"#.utf8)
        let placement = try JSONDecoder().decode(BigViewPlacement.self, from: old)
        #expect(placement.panelX == -300 && placement.artworkBottom == 708 && placement.lyricsX == nil)
    }
}
