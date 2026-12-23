import Foundation
import Testing
@testable import LockWidg

struct SpotifySnapshotTests {
    private func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, item) in items.enumerated() {
            list.insert(item, at: index + 1)
        }
        return list
    }

    @Test func fullTrack() {
        let snapshot = SpotifySnapshot(descriptor: list([
            NSAppleEventDescriptor(string: "playing"),
            NSAppleEventDescriptor(double: 61.5),
            NSAppleEventDescriptor(string: "Song"),
            NSAppleEventDescriptor(string: "Artist"),
            NSAppleEventDescriptor(string: "Album"),
            NSAppleEventDescriptor(string: "https://i.scdn.co/image/abc"),
            NSAppleEventDescriptor(int32: 215_000),
            NSAppleEventDescriptor(string: "spotify:track:1"),
        ]))

        #expect(snapshot.state == .playing)
        #expect(snapshot.position == 61.5)
        #expect(snapshot.track?.name == "Song")
        #expect(snapshot.track?.artist == "Artist")
        #expect(snapshot.track?.album == "Album")
        #expect(snapshot.track?.artworkURL == URL(string: "https://i.scdn.co/image/abc"))
        #expect(snapshot.track?.duration == 215)
        #expect(snapshot.track?.rawDuration == 215_000)
    }

    @Test func readsRepeat() {
        let on = SpotifySnapshot(descriptor: list([
            NSAppleEventDescriptor(string: "playing"), NSAppleEventDescriptor(double: 1),
            NSAppleEventDescriptor(string: "Song"), NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""), NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(int32: 1000), NSAppleEventDescriptor(string: "id"),
            NSAppleEventDescriptor(boolean: true),
        ]))
        #expect(on.repeating)
        // Older result lists without the ninth item mean off.
        let missing = SpotifySnapshot(descriptor: list([NSAppleEventDescriptor(string: "playing")]))
        #expect(!missing.repeating)
    }

    /// Spotify playing on another device can leave fields empty.
    @Test func missingFieldsNeverFail() {
        let snapshot = SpotifySnapshot(descriptor: list([
            NSAppleEventDescriptor(string: "paused"),
            NSAppleEventDescriptor(double: 0),
            NSAppleEventDescriptor(string: "Song"),
            NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(int32: 0),
            NSAppleEventDescriptor(string: ""),
        ]))

        #expect(snapshot.state == .paused)
        #expect(snapshot.track?.name == "Song")
        #expect(snapshot.track?.artist == "")
        #expect(snapshot.track?.artworkURL == nil)
        #expect(snapshot.track?.duration == 0)
    }

    @Test func noTrack() {
        let snapshot = SpotifySnapshot(descriptor: list([
            NSAppleEventDescriptor(string: "stopped"),
        ]))
        #expect(snapshot.state == .stopped)
        #expect(snapshot.track == nil)
        #expect(snapshot.position == 0)
    }

    @Test func emptyResult() {
        let snapshot = SpotifySnapshot(descriptor: NSAppleEventDescriptor.list())
        #expect(snapshot.state == .stopped)
        #expect(snapshot.track == nil)
    }

    @Test func rejectsNonHTTPSArtwork() {
        let snapshot = SpotifySnapshot(descriptor: list([
            NSAppleEventDescriptor(string: "playing"),
            NSAppleEventDescriptor(double: 0),
            NSAppleEventDescriptor(string: "Song"),
            NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: "file:///etc/hosts"),
            NSAppleEventDescriptor(int32: 1000),
            NSAppleEventDescriptor(string: "id"),
        ]))
        #expect(snapshot.track?.artworkURL == nil)
    }
}

struct SpotifyPlaybackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func playback(_ state: SpotifyPlayerState, position: TimeInterval, duration: TimeInterval) -> SpotifyPlayback {
        SpotifyPlayback(
            state: state,
            track: SpotifyTrack(id: "1", name: "", artist: "", album: "", artworkURL: nil, duration: duration, rawDuration: duration * 1000),
            position: position,
            positionDate: start
        )
    }

    @Test func movesForwardWhilePlaying() {
        let value = playback(.playing, position: 10, duration: 200).position(at: start.addingTimeInterval(3))
        #expect(value == 13)
    }

    @Test func holdsWhilePaused() {
        let value = playback(.paused, position: 10, duration: 200).position(at: start.addingTimeInterval(30))
        #expect(value == 10)
    }

    @Test func stopsAtDuration() {
        let value = playback(.playing, position: 195, duration: 200).position(at: start.addingTimeInterval(60))
        #expect(value == 200)
    }
}

struct ArtworkCacheTests {
    @Test func trimsOldestFilesToLimit() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ArtworkCacheTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ArtworkCache(directory: directory, limit: 2500)

        for index in 0..<4 {
            await cache.store(Data(repeating: UInt8(index), count: 1000), for: URL(string: "https://example.com/\(index)")!)
            // Distinct modification dates, so "oldest" is well defined.
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(await cache.totalSize() <= 2500)
        // The newest file survives.
        let newest = await cache.data(for: URL(string: "https://example.com/3")!)
        #expect(newest == Data(repeating: 3, count: 1000))
    }
}

struct SpotifyPulseTests {
    private func list(_ values: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, value) in values.enumerated() { list.insert(value, at: index + 1) }
        return list
    }

    @Test func readsPositionAndVolume() {
        let pulse = SpotifyPulse(descriptor: list([.init(double: 76.3), .init(int32: 45)]))
        #expect(pulse?.position == 76.3)
        #expect(pulse?.volume == 0.45)
        #expect(SpotifyPulse(descriptor: .list()) == nil)
        #expect(SpotifySnapshot.volume(.init(int32: -1)) == nil)
    }

    @Test func noticesDraggingOnAnotherDevice() {
        let now = Date(timeIntervalSince1970: 1000)
        let playback = SpotifyPlayback(state: .playing, track: nil, position: 100, positionDate: now)
        #expect(!playback.isOff(from: 105.4, at: now + 5))
        #expect(playback.isOff(from: 40, at: now + 5))
        #expect(playback.isOff(from: 160, at: now + 5))
    }

    @MainActor @Test func loudnessCombinesBothVolumes() {
        #expect(VolumeRow.loudness(mac: 0.5, spotify: 0.5) == 0.25)
        #expect(VolumeRow.loudness(mac: 0.5, spotify: nil) == 0.5)
        #expect(VolumeRow.loudness(mac: nil, spotify: 1) == nil)
    }
}
