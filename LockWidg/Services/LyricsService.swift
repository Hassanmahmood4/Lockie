import CryptoKit
import Foundation
import Observation
import OSLog

@MainActor
protocol LyricsServicing: AnyObject, Observable {
    /// Of the last song asked for. Nil when it has no timed lyrics.
    var lyrics: Lyrics? { get }
    /// Finds the song's lyrics, unless they are already there.
    func load(for track: SpotifyTrack) async
}

/// Timed lyrics from LRCLIB, a free library that needs no key. Asks once per
/// song and only while lyrics are shown, then keeps the answer on disk.
@MainActor
@Observable
final class LyricsService: LyricsServicing {
    private(set) var lyrics: Lyrics?

    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let cache: LyricsCache
    @ObservationIgnored private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "Lyrics")

    init(session: URLSession = .shared, cache: LyricsCache = LyricsCache()) {
        self.session = session
        self.cache = cache
    }

    func load(for track: SpotifyTrack) async {
        guard lyrics?.trackID != track.id else { return }
        lyrics = nil
        // Not for advertisements and podcasts.
        guard track.id.hasPrefix("spotify:track:") || track.id.hasPrefix("spotify:local:"), !track.name.isEmpty else { return }

        if let saved = await cache.lyrics(for: track.id) {
            guard !Task.isCancelled else { return }
            lyrics = saved.lines.isEmpty ? nil : saved
            return
        }
        // Without a connection, tries twice more while the song is showing.
        for delay in [0, 20, 60] {
            do {
                try await Task.sleep(for: .seconds(delay), tolerance: .seconds(delay / 5))
                let lines = try await fetch(track)
                let found = Lyrics(trackID: track.id, lines: lines)
                await cache.save(found)
                guard !Task.isCancelled else { return }
                lyrics = lines.isEmpty ? nil : found
                return
            } catch {
                guard !Task.isCancelled else { return }
                logger.info("Lyrics not loaded: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: LRCLIB

    struct Answer: Decodable {
        var duration: Double?
        var syncedLyrics: String?
    }

    /// Empty when the library has no timed lyrics for the song.
    private func fetch(_ track: SpotifyTrack) async throws -> [LyricLine] {
        let names = [URLQueryItem(name: "track_name", value: track.name), URLQueryItem(name: "artist_name", value: track.artist)]
        let exact: Answer? = try await get("get", names + [
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))),
        ])
        if let text = exact?.syncedLyrics {
            let lines = Lyrics.parse(text)
            if !lines.isEmpty { return lines }
        }
        // The same song often sits under another album.
        let others: [Answer] = try await get("search", names) ?? []
        return Self.best(of: others, duration: track.duration).map(Lyrics.parse) ?? []
    }

    /// Another length means another recording, whose times would be wrong.
    nonisolated static func best(of answers: [Answer], duration: TimeInterval) -> String? {
        answers
            .compactMap { answer -> (text: String, off: Double)? in
                guard let text = answer.syncedLyrics, !text.isEmpty, let length = answer.duration else { return nil }
                return (text, abs(length - duration))
            }
            .filter { $0.off <= 3 }
            .min { $0.off < $1.off }?.text
    }

    /// Nil when the library does not know the song.
    private func get<T: Decodable>(_ path: String, _ items: [URLQueryItem]) async throws -> T? {
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        components.queryItems = items
        // A plus sign would be read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, response) = try await session.data(for: URLRequest(url: components.url!, timeoutInterval: 15))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// One small file per song in the Caches folder. Songs without lyrics are
/// remembered too, and asked for again after a week.
actor LyricsCache {
    private let directory: URL
    private let limit: Int
    private static let missingAge: TimeInterval = 7 * 24 * 3600

    init(directory: URL = URL.cachesDirectory.appending(path: "io.github.hassanmahmood4.lockwidg/Lyrics"), limit: Int = 500) {
        self.directory = directory
        self.limit = limit
    }

    func lyrics(for trackID: String) -> Lyrics? {
        let file = file(for: trackID)
        guard let data = try? Data(contentsOf: file), let lyrics = try? JSONDecoder().decode(Lyrics.self, from: data) else { return nil }
        if lyrics.lines.isEmpty {
            let saved = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if Date.now.timeIntervalSince(saved) > Self.missingAge { return nil }
        }
        return lyrics
    }

    func save(_ lyrics: Lyrics) {
        guard let data = try? JSONEncoder().encode(lyrics) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(for: lyrics.trackID), options: .atomic)
        trim()
    }

    private func trim() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > limit else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - limit) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func file(for trackID: String) -> URL {
        let name = SHA256.hash(data: Data(trackID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name)
    }
}

#if DEBUG
/// For previews and tests.
@MainActor
@Observable
final class FakeLyricsService: LyricsServicing {
    var lyrics: Lyrics?
    init(lyrics: Lyrics? = nil) { self.lyrics = lyrics }
    func load(for track: SpotifyTrack) async {}
}
#endif
