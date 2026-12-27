import Foundation

struct LyricLine: Codable, Equatable, Sendable {
    /// Seconds from the start of the song.
    var time: TimeInterval
    /// Empty while nobody sings.
    var text: String
}

struct Lyrics: Codable, Equatable, Sendable {
    var trackID: String
    /// Sorted by time.
    var lines: [LyricLine]

    /// Lines start to move this much early, so they arrive as they are sung.
    static let lead: TimeInterval = 0.35

    /// A blank before the first and after the last line, and a note while
    /// nobody sings.
    func text(_ index: Int) -> String {
        guard lines.indices.contains(index) else { return " " }
        return lines[index].text.nonEmpty ?? "♪"
    }

    /// The line being sung, or nil before the first one.
    func index(at position: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= position { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    /// The moments the shown line changes, so a view wakes only for those.
    func changes(during playback: SpotifyPlayback) -> [Date] {
        var dates = [playback.positionDate]
        guard playback.state == .playing else { return dates }
        for line in lines where line.time - Self.lead > playback.position {
            dates.append(playback.positionDate.addingTimeInterval(line.time - Self.lead - playback.position))
        }
        return dates
    }

    /// Reads the LRC format: `[01:23.45] words`, with one or more times in
    /// front. Lines without a time, such as `[ar: ...]`, are left out.
    static func parse(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = raw[...]
            var times: [TimeInterval] = []
            while let match = rest.prefixMatch(of: /\s*\[(\d{1,3}):(\d{1,2}(?:\.\d{1,3})?)\]/) {
                if let minutes = Double(match.1), let seconds = Double(match.2) { times.append(minutes * 60 + seconds) }
                rest = rest[match.range.upperBound...]
            }
            guard !times.isEmpty else { continue }
            // Some files also time each word, as <01:23.45>.
            let words = rest.replacing(/<\d{1,3}:\d{1,2}(?:\.\d{1,3})?>/, with: "").trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: words) }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

enum LyricsAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case left, centre, right
    var id: String { rawValue }
    var title: String {
        switch self {
        case .left: "Left"
        case .centre: "Centre"
        case .right: "Right"
        }
    }
}

enum LyricsColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case white, artwork, clock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: "White"
        case .artwork: "Artwork"
        case .clock: "Same as Clock"
        }
    }
}

/// How the lyrics look. Where they sit is part of `BigViewPlacement`.
struct LyricsSettings: Codable, Equatable, Sendable {
    /// The text size, in design points. The current line is only brighter.
    var size: Double = 25
    var lineCount = 5
    var alignment = LyricsAlignment.left
    var color = LyricsColor.white

    static let sizeRange: ClosedRange<Double> = 16...40
    static let lineCounts = [1, 3, 5]
    /// A long line wraps to at most this many rows.
    static let mostRows = 3

    func clamped() -> LyricsSettings {
        var copy = self
        copy.size = size.clamped(to: Self.sizeRange)
        if !Self.lineCounts.contains(lineCount) { copy.lineCount = 5 }
        return copy
    }

    /// The box, in design points: room for a current line of two rows with
    /// the others around it, and always for one of three rows. With five
    /// lines, a next line of three rows fits too.
    /// Narrow enough to fit beside the largest artwork.
    var boxSize: CGSize {
        CGSize(width: (size * 16).clamped(to: 320...460), height: (size * max(2.4 + 1.75 * Double(lineCount - 1), 1.2 * Double(Self.mostRows))).rounded(.up))
    }
}
