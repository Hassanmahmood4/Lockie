import AppKit
import Foundation
import Testing
@testable import Lockie

struct LyricsTests {
    private let song = Lyrics(trackID: "a", lines: [.init(time: 10, text: "One"), .init(time: 14.5, text: "Two"), .init(time: 20, text: "")])

    @Test func readsTimedLines() {
        let lines = Lyrics.parse("[ar: Someone]\n[00:12.50] First\n[01:02.1][00:20] Twice\r\n[00:30.00]\n[00:40.00] <00:40.10>By <00:40.60>word\nno time")
        #expect(lines.map(\.time) == [12.5, 20, 30, 40, 62.1])
        #expect(lines.map(\.text) == ["First", "Twice", "", "By word", "Twice"])
    }

    @Test func findsTheCurrentLine() {
        #expect(song.index(at: 0) == nil)
        #expect(song.index(at: 10) == 0)
        #expect(song.index(at: 14.4) == 0)
        #expect(song.index(at: 500) == 2)
    }

    @Test func wakesOnlyWhenTheLineChanges() {
        let now = Date(timeIntervalSince1970: 1000)
        var playback = SpotifyPlayback(state: .playing, track: nil, position: 12, positionDate: now)
        let waits = song.changes(during: playback).map { $0.timeIntervalSince(now) }
        #expect(waits.count == 3 && waits[0] == 0)
        #expect(abs(waits[1] - (2.5 - Lyrics.lead)) < 0.001 && abs(waits[2] - (8 - Lyrics.lead)) < 0.001)
        playback.state = .paused
        #expect(song.changes(during: playback) == [now])
    }

    @MainActor @Test func currentLineStaysInTheMiddle() {
        for middle in [30.0, 60] {
            let heights: [Int: CGFloat] = [3: 30, 4: 60, 5: middle, 6: 30, 7: 60, 8: 30, 2: 30]
            let places = LyricsLinesView.places(heights: heights, current: 5, visible: 2, gap: 12, boxHeight: 206)
            #expect(places[5] == .init(offset: 0, opacity: 1))
            // Upcoming lines are below, and the extra ones are hidden.
            #expect(places[6]!.offset < 0 && places[4]!.offset > 0)
            #expect(places[2]!.opacity == 0 && places[8]!.opacity == 0)
            for (index, place) in places where place.opacity > 0 && index != 5 {
                #expect(abs(place.offset) + heights[index]! / 2 <= 103.5)
            }
            for index in 2..<8 {
                let upper = places[index]!, lower = places[index + 1]!
                #expect(upper.offset - heights[index]! / 2 > lower.offset + heights[index + 1]! / 2)
            }
        }
    }

    @MainActor @Test func nextLineSlidesAndAJumpDoesNot() {
        let song = Lyrics(trackID: "x", lines: (0..<20).map { LyricLine(time: Double($0), text: "Line \($0)") })
        let view = LyricsLinesView(frame: NSRect(x: 0, y: 0, width: 400, height: 206))
        let style = LyricsLinesView.Style(settings: LyricsSettings(), color: .white, scale: 1)
        func slides(_ layer: CALayer) -> [CASpringAnimation] {
            (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CASpringAnimation }.filter { $0.keyPath == "position" }
        }
        func isMoving(_ layer: CALayer) -> Bool { !slides(layer).isEmpty }
        func moving() -> Int { view.layer!.sublayers!.filter { isMoving($0) }.count }
        view.show(song, current: 3, style: style, moves: true)
        #expect(view.layer!.sublayers!.count == 7 && moving() == 0)
        view.show(song, current: 4, style: style, moves: true)
        #expect(moving() == 7)
        // Letters that change size look distorted on the way.
        #expect(view.layer!.sublayers!.allSatisfy { CATransform3DIsIdentity($0.transform) })
        // A spring that never bounces past its place, and ends by itself.
        let slide = view.layer!.sublayers!.lazy.flatMap { slides($0) }.first
        #expect(slide != nil && slide!.damping >= 2 * (slide!.stiffness * slide!.mass).squareRoot() - 0.001)
        #expect(slide!.duration > 0.5 && slide!.duration < 3 && slide!.isAdditive)
        // A quick next line joins the slide instead of replacing it.
        view.show(song, current: 5, style: style, moves: true)
        #expect(view.layer!.sublayers!.contains { slides($0).count == 2 })
        // The new line waits, hidden, without crossing the others.
        let new = view.layer!.sublayers!.filter { !isMoving($0) }
        #expect(new.count == 1 && new[0].opacity == 0)
        view.show(song, current: 15, style: style, moves: true)
        #expect(view.layer!.sublayers!.count == 7 && moving() == 0)
        view.show(song, current: 16, style: style, moves: false)
        #expect(moving() == 0)
    }

    @MainActor @Test func movesTheLinesItselfOnTheLockScreen() async throws {
        let song = Lyrics(trackID: "x", lines: (0..<20).map { LyricLine(time: Double($0), text: "Line \($0)") })
        let view = LyricsLinesView(frame: NSRect(x: 0, y: 0, width: 400, height: 235))
        view.movesItself = true
        let style = LyricsLinesView.Style(settings: LyricsSettings(), color: .white, scale: 1)
        func brightest() -> CALayer { view.layer!.sublayers!.max { $0.opacity < $1.opacity }! }
        view.show(song, current: 3, style: style, moves: true)
        #expect(!view.isSliding)
        let old = brightest(), middle = old.position

        view.show(song, current: 4, style: style, moves: true)
        #expect(view.isSliding && old.animationKeys() == nil && old.position == middle)
        try await Task.sleep(for: .seconds(0.2))
        view.place(at: CACurrentMediaTime())
        let halfway = old.position.y
        #expect(halfway > middle.y && old.opacity < 1 && old.opacity > 0.45)

        // A quick next line carries on from there, without a jump.
        view.show(song, current: 5, style: style, moves: true)
        view.place(at: CACurrentMediaTime())
        #expect(abs(old.position.y - halfway) < 2)

        // Everything ends exactly in its place, and then nothing runs.
        view.place(at: CACurrentMediaTime() + 5)
        #expect(!view.isSliding && brightest().position == middle && brightest().opacity == 1)
        #expect(LyricsLinesView.remaining(after: 0) == 1 && LyricsLinesView.remaining(after: LyricsLinesView.slideLength) < 0.001)

        // Closing the window during a slide stops it, or it would never end.
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.show(song, current: 6, style: style, moves: true)
        #expect(view.isSliding)
        window.contentView = nil
        #expect(!view.isSliding)

        // A jump while lines slide stops them.
        view.show(song, current: 7, style: style, moves: true)
        view.show(song, current: 15, style: style, moves: true)
        #expect(!view.isSliding)
    }

    @MainActor @Test func keepsASteadyFrameRate() {
        #expect(LyricsLinesView.frameRate(screen: 120) == 60)
        #expect(LyricsLinesView.frameRate(screen: 60) == 60)
        #expect(LyricsLinesView.frameRate(screen: 50) == 50)
        #expect(LyricsLinesView.frameRate(screen: nil) == 60)
    }

    @MainActor @Test func longLinesWrapWithoutShrinking() {
        let style = LyricsLinesView.Style(settings: LyricsSettings(), color: .white, scale: 1)
        let short = LyricsLinesView.fitted("Short", style: style, width: 400).1
        let (text, long) = LyricsLinesView.fitted(String(repeating: "many words ", count: 30), style: style, width: 400)
        #expect(short > 20 && long > 2.5 * short && long <= 3 * short + 2)
        #expect((text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == CGFloat(LyricsSettings().size))
        for count in LyricsSettings.lineCounts {
            var settings = LyricsSettings()
            settings.lineCount = count
            #expect(settings.boxSize.height >= long)
        }
        // A next line of three rows shows before its turn, at every size.
        for size in stride(from: LyricsSettings.sizeRange.lowerBound, through: LyricsSettings.sizeRange.upperBound, by: 1) {
            var settings = LyricsSettings()
            settings.size = size
            let style = LyricsLinesView.Style(settings: settings, color: .white, scale: 1)
            let row = LyricsLinesView.fitted("Short", style: style, width: 400).1
            let places = LyricsLinesView.places(heights: [0: row, 1: 3 * row], current: 0, visible: 2, gap: size * 0.5, boxHeight: settings.boxSize.height)
            #expect(places[1]!.opacity > 0)
        }
    }

    @Test func ignoresOtherRecordings() {
        let answers = [
            LyricsService.Answer(duration: 240, syncedLyrics: "live"),
            LyricsService.Answer(duration: 202, syncedLyrics: "close"),
            LyricsService.Answer(duration: 200, syncedLyrics: nil),
            LyricsService.Answer(duration: 201, syncedLyrics: "closest"),
        ]
        #expect(LyricsService.best(of: answers, duration: 200) == "closest")
        #expect(LyricsService.best(of: answers, duration: 300) == nil)
    }

    @Test func remembersSongsAndTrims() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "LyricsTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = LyricsCache(directory: folder, limit: 2)
        await cache.save(song)
        #expect(await cache.lyrics(for: "a") == song)
        await cache.save(Lyrics(trackID: "b", lines: []))
        #expect(await cache.lyrics(for: "b")?.lines.isEmpty == true)
        await cache.save(Lyrics(trackID: "c", lines: []))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }

    @MainActor @Test func settingsAreOffAndSaved() throws {
        let name = "LyricsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(!settings.showLyrics)
        settings.showLyrics = true
        settings.lyrics.lineCount = 3
        let again = AppSettings(defaults: defaults)
        #expect(again.showLyrics && again.lyrics.lineCount == 3)
    }
}
