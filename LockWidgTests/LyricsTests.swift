import Foundation
import Testing
@testable import LockWidg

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
        #expect(song.changes(during: playback) == [now, now + 2.5, now + 8])
        playback.state = .paused
        #expect(song.changes(during: playback) == [now])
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
