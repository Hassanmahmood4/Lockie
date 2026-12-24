import AppKit

/// Where the user put the artwork and the player in the Big View, in design
/// points. `x` is measured from the middle of the screen, so a placement also
/// fits other displays.
struct BigViewPlacement: Codable, Equatable, Sendable {
    var artworkX: CGFloat = 0
    /// The artwork grows and shrinks with the clock from its bottom edge.
    var artworkBottom: CGFloat = AmbientLayout.artworkBottom
    var panelX: CGFloat = 0
    var panelTop: CGFloat = AmbientLayout.fullPanelTop
    /// Nil for the standard place: right of the middle, level with the
    /// artwork. Optional, so placements saved before lyrics still load.
    var lyricsX: CGFloat?
    var lyricsCentre: CGFloat?

    static let standard = BigViewPlacement()
}

enum BigViewItem: CaseIterable, Sendable {
    case artwork
    case panel
    case lyrics
}

/// Places the Big View's artwork, player and lyrics on a grid, so that they never
/// cover each other, the clock or the screen's edges. They may cover the login
/// items (the user's choice): typing and Touch ID still reach macOS.
///
/// All rectangles are in design points, with x = 0 in the middle of the screen.
struct BigViewLayout: Equatable, Sendable {
    /// The grid runs through the standard places, so they can be found again.
    static let grid: CGFloat = 20
    /// Between the artwork, the player and the lyrics.
    static let itemGap: CGFloat = 20
    static let clockGap: CGFloat = 12
    static let lyricsX: CGFloat = 440
    /// From the sides and the bottom of the screen.
    static let margin: CGFloat = 40

    let bounds: CGRect
    let artworkSide: CGFloat
    /// Nil when lyrics are off.
    let lyricsSize: CGSize?
    /// The date row and the numerals.
    let clock: [CGRect]

    /// - Parameter screen: the screen's size in design points.
    init(screen: CGSize, artworkSide: CGFloat, lyricsSize: CGSize? = nil, clock: [CGRect]) {
        let half = max(screen.width / 2 - Self.margin, AmbientLayout.fullPanelSize.width / 2)
        // Never above the standard place, however short the screen is.
        let bottom = max(screen.height - Self.margin, AmbientLayout.fullPanelTop + AmbientLayout.fullPanelSize.height)
        bounds = CGRect(x: -half, y: AmbientLayout.clockTop, width: 2 * half, height: bottom - AmbientLayout.clockTop)
        self.artworkSide = artworkSide
        self.lyricsSize = lyricsSize
        self.clock = clock
    }

    struct Frames: Equatable, Sendable {
        var artwork: CGRect
        var panel: CGRect
        /// Nil when lyrics are off, or when there is no room for them.
        var lyrics: CGRect?

        subscript(item: BigViewItem) -> CGRect? {
            switch item {
            case .artwork: artwork
            case .panel: panel
            case .lyrics: lyrics
            }
        }

        func others(than item: BigViewItem) -> [CGRect] {
            BigViewItem.allCases.filter { $0 != item }.compactMap { self[$0] }
        }
    }

    /// The places to use now. A saved place that no longer fits, for example
    /// because the clock grew, gives way to the nearest free one. The saved
    /// place itself is kept, and used again when there is room.
    func frames(for placement: BigViewPlacement) -> Frames {
        let wantedPanel = rect(.panel, x: placement.panelX, anchor: placement.panelTop)
        let panel = nearestFree(.panel, to: wantedPanel, avoiding: []) ?? wantedPanel
        let wantedArtwork = rect(.artwork, x: placement.artworkX, anchor: placement.artworkBottom)
        let artwork = nearestFree(.artwork, to: wantedArtwork, avoiding: [panel]) ?? wantedArtwork
        // The lyrics come last, so they never push the others away.
        var lyrics: CGRect?
        if lyricsSize != nil {
            let wanted = rect(.lyrics, x: placement.lyricsX ?? Self.lyricsX, anchor: placement.lyricsCentre ?? artwork.midY)
            lyrics = nearestFree(.lyrics, to: wanted, avoiding: [artwork, panel])
        }
        return Frames(artwork: artwork, panel: panel, lyrics: lyrics)
    }

    /// Moves one item to the free grid place nearest to `centre`. The
    /// others stay where they are.
    func moving(_ item: BigViewItem, to centre: CGPoint, in placement: BigViewPlacement) -> BigViewPlacement {
        let current = frames(for: placement)
        guard let size = current[item]?.size else { return placement }
        let wanted = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        guard let found = nearestOnGrid(item, to: wanted, avoiding: current.others(than: item)) else { return placement }

        // All are saved as they are seen, so the others cannot jump.
        var result = BigViewPlacement(
            artworkX: current.artwork.midX, artworkBottom: current.artwork.maxY,
            panelX: current.panel.midX, panelTop: current.panel.minY,
            lyricsX: current.lyrics?.midX ?? placement.lyricsX, lyricsCentre: current.lyrics?.midY ?? placement.lyricsCentre
        )
        switch item {
        case .artwork:
            result.artworkX = found.midX
            result.artworkBottom = found.maxY
        case .panel:
            result.panelX = found.midX
            result.panelTop = found.minY
        case .lyrics:
            result.lyricsX = found.midX
            result.lyricsCentre = found.midY
        }
        return result
    }

    func isFree(_ rect: CGRect, avoiding others: [CGRect]) -> Bool {
        // Half a point of room for rounding.
        guard bounds.insetBy(dx: -0.5, dy: -0.5).contains(rect) else { return false }
        if clock.contains(where: { Self.overlaps(rect, $0, gap: Self.clockGap) }) { return false }
        return !others.contains { Self.overlaps(rect, $0, gap: Self.itemGap) }
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect, gap: CGFloat) -> Bool {
        a.insetBy(dx: 0.25 - gap, dy: 0.25 - gap).intersects(b)
    }

    private func nearestFree(_ item: BigViewItem, to wanted: CGRect, avoiding others: [CGRect]) -> CGRect? {
        isFree(wanted, avoiding: others) ? wanted : nearestOnGrid(item, to: wanted, avoiding: others)
    }

    /// Tries every grid place: about two thousand quick checks at most.
    private func nearestOnGrid(_ item: BigViewItem, to wanted: CGRect, avoiding others: [CGRect]) -> CGRect? {
        let standard: CGFloat = switch item {
        case .artwork: AmbientLayout.artworkBottom
        case .panel: AmbientLayout.fullPanelTop
        case .lyrics: 400
        }
        let columns = Int(bounds.maxX / Self.grid)
        var anchors = (-40...40).map { standard + CGFloat($0) * Self.grid }
        // Also offers the places level with the others, for side by side.
        let half = wanted.height / 2
        for other in others {
            switch item {
            case .artwork: anchors.append(other.midY + half)
            case .panel: anchors.append(other.midY - half)
            case .lyrics: anchors.append(other.midY)
            }
        }

        var best: (rect: CGRect, distance: CGFloat)?
        for anchor in anchors {
            for column in -columns...columns {
                let candidate = rect(item, x: CGFloat(column) * Self.grid, anchor: anchor)
                let dx = candidate.midX - wanted.midX
                let dy = candidate.midY - wanted.midY
                let distance = dx * dx + dy * dy
                if let best, distance >= best.distance { continue }
                if isFree(candidate, avoiding: others) { best = (candidate, distance) }
            }
        }
        return best?.rect
    }

    private func rect(_ item: BigViewItem, x: CGFloat, anchor: CGFloat) -> CGRect {
        switch item {
        case .artwork:
            CGRect(x: x - artworkSide / 2, y: anchor - artworkSide, width: artworkSide, height: artworkSide)
        case .panel:
            CGRect(x: x - AmbientLayout.fullPanelSize.width / 2, y: anchor, width: AmbientLayout.fullPanelSize.width, height: AmbientLayout.fullPanelSize.height)
        case .lyrics:
            CGRect(x: x - (lyricsSize?.width ?? 0) / 2, y: anchor - (lyricsSize?.height ?? 0) / 2, width: lyricsSize?.width ?? 0, height: lyricsSize?.height ?? 0)
        }
    }
}

extension BigViewLayout {
    /// The layout for the current clock on a screen of this size, in points.
    @MainActor
    init(services: AmbientServices, size: CGSize) {
        let settings = services.settings.clock(for: .full)
        let bottom = ClockBlock.bottom(settings: settings, layout: .full, weather: services.weather, battery: services.battery)
        let scale = max(AmbientLayout(size: size).scale, 0.01)
        self.init(
            screen: CGSize(width: size.width / scale, height: size.height / scale),
            artworkSide: AmbientLayout.artworkSide(clockBottom: bottom),
            lyricsSize: services.settings.showLyrics ? services.settings.lyrics.boxSize : nil,
            clock: Self.clockFrames(settings: settings, bottom: bottom, hasBattery: services.battery.hasBattery)
        )
    }

    /// As wide as they can get, so nothing moves when the time, date or
    /// weather changes.
    @MainActor
    private static func clockFrames(settings: ClockSettings, bottom: CGFloat, hasBattery: Bool) -> [CGRect] {
        var row = widestDate
        if settings.showsWeather { row += 14 + 320 }
        if settings.showsBattery && hasBattery { row += 16 + 70 }
        let glyphs = ClockGlyphCache.shared.glyphs(
            for: ClockGlyphBuilder.referenceDate, settings: settings, maxHeight: ClockSettings.maxHeight(for: .full)
        )
        // The reference time starts with a narrow 1; 20:08 is wider.
        let numerals = glyphs.size.width + 0.2 * settings.size
        let top = AmbientLayout.clockTop + ClockBlock.dateHeight + ClockBlock.spacing
        return [
            CGRect(x: -row / 2, y: AmbientLayout.clockTop, width: row, height: ClockBlock.dateHeight),
            CGRect(x: -numerals / 2, y: top, width: numerals, height: max(bottom - top, 0)),
        ]
    }

    /// The longest date of a year in the user's language, in the date's font.
    @MainActor private static let widestDate: CGFloat = {
        let font = NSFont.systemFont(ofSize: 21, weight: .semibold)
        return (0..<366).map { day in
            let date = ClockGlyphBuilder.referenceDate.addingTimeInterval(Double(day) * 86_400)
            let text = date.formatted(.dateTime.weekday(.wide).month(.wide).day())
            return (text as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 280
    }()
}
