import AppKit
import SwiftUI

/// The wallpaper's subject in front of the clock: where it goes, and when it
/// covers too much of the time to be shown.
struct ClockDepth {
    let cutout: CGImage
    /// Where the cut-out sits, in the view's points.
    let frame: CGRect

    /// The coordinate space of the whole view.
    static let space = "ambient"

    /// The most of the clock's shape the subject may cover.
    static let maxCoverage = 0.35
    /// Less than this is not worth drawing.
    static let minCoverage = 0.002

    enum Status {
        case shown(ClockDepth)
        case off
        case looking
        case noSubject
        case missesClock
        case coversTooMuch

        /// Nothing to switch on with this wallpaper.
        var isUnavailable: Bool {
            if case .noSubject = self { return true }
            return false
        }

        var explanation: String {
            switch self {
            case .shown, .off: "Puts your wallpaper's subject in front of the clock."
            case .looking: "Looking for a subject in your wallpaper."
            case .noSubject: "No subject was found in your wallpaper."
            case .missesClock: "The subject does not reach the clock. A larger clock may help."
            case .coversTooMuch: "Hidden, as the subject would cover too much of the clock. Another size or style may help."
            }
        }
    }

    /// For the Small Player's clock on a view of this size.
    @MainActor
    static func status(services: AmbientServices, size: CGSize) -> Status {
        let settings = services.settings.compactClock
        let wallpaper = services.wallpaper
        let subject: DepthSubject
        switch services.depth.result(for: wallpaper.image) {
        case .noSubject: return .noSubject
        case .unknown: return settings.showsDepth ? .looking : .off
        case .subject(let found): subject = found
        }
        guard settings.showsDepth else { return .off }

        let picture = wallpaper.scaling.frame(
            imageSize: CGSize(width: subject.source.width, height: subject.source.height),
            in: size,
            backingScale: NSScreen.screens.first?.backingScaleFactor ?? 2
        )
        let covered = DepthCoverageCache.shared.coverage(of: settings, by: subject, picture: picture, size: size)
        if covered < minCoverage { return .missesClock }
        if covered > maxCoverage { return .coversTooMuch }
        return .shown(ClockDepth(
            cutout: subject.cutout,
            frame: CGRect(
                x: picture.minX + subject.bounds.minX * picture.width,
                y: picture.minY + subject.bounds.minY * picture.height,
                width: subject.bounds.width * picture.width,
                height: subject.bounds.height * picture.height
            )
        ))
    }

    /// How much of the numerals the subject covers, from 0 to 1.
    static func coverage(of glyphs: ClockGlyphs, clock: CGRect, by grid: DepthGrid, picture: CGRect) -> Double {
        guard glyphs.size.width > 0, glyphs.size.height > 0, picture.width > 0, picture.height > 0 else { return 0 }
        let columns = 200
        let rows = max(1, Int((CGFloat(columns) * glyphs.size.height / glyphs.size.width).rounded()))
        guard let context = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let data = context.data else { return 0 }
        // Core Graphics counts from the bottom, the outline from the top.
        context.translateBy(x: 0, y: CGFloat(rows))
        context.scaleBy(x: CGFloat(columns) / glyphs.size.width, y: -CGFloat(rows) / glyphs.size.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.addPath(glyphs.path.cgPath)
        context.fillPath()

        let ink = data.assumingMemoryBound(to: UInt8.self)
        var total = 0.0, covered = 0.0
        for row in 0..<rows {
            let y = clock.minY + (CGFloat(row) + 0.5) / CGFloat(rows) * clock.height
            let gridY = Int(((y - picture.minY) / picture.height * CGFloat(grid.height)).rounded(.down))
            for column in 0..<columns {
                let amount = Double(ink[row * columns + column])
                guard amount > 0 else { continue }
                total += amount
                let x = clock.minX + (CGFloat(column) + 0.5) / CGFloat(columns) * clock.width
                let gridX = Int(((x - picture.minX) / picture.width * CGFloat(grid.width)).rounded(.down))
                guard (0..<grid.width).contains(gridX), (0..<grid.height).contains(gridY) else { continue }
                covered += amount * Double(grid.values[gridY * grid.width + gridX]) / 255
            }
        }
        return total > 0 ? covered / total : 0
    }
}

extension WallpaperScaling {
    /// Where the whole picture sits, matching `WallpaperView` and macOS. It
    /// can reach outside the screen.
    func frame(imageSize: CGSize, in size: CGSize, backingScale: CGFloat) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let horizontal = size.width / imageSize.width, vertical = size.height / imageSize.height
        let fitted: CGSize = switch self {
        case .stretch: size
        case .fill: imageSize * max(horizontal, vertical)
        case .fit: imageSize * min(horizontal, vertical)
        case .center: imageSize * (1 / backingScale)
        }
        return CGRect(
            x: (size.width - fitted.width) / 2,
            y: (size.height - fitted.height) / 2,
            width: fitted.width,
            height: fitted.height
        )
    }
}

private func * (size: CGSize, factor: CGFloat) -> CGSize {
    CGSize(width: size.width * factor, height: size.height * factor)
}

/// Measured once per clock, picture and size, not on every redraw. It uses
/// the layout's fixed time, so Depth never comes and goes with the minutes.
@MainActor
private final class DepthCoverageCache {
    static let shared = DepthCoverageCache()

    private struct Key: Hashable {
        var settings: ClockSettings
        var cutout: ObjectIdentifier
        var picture: CGRect
        var size: CGSize
        var uses24Hour: Bool
    }

    private var entries: [Key: Double] = [:]

    func coverage(of settings: ClockSettings, by subject: DepthSubject, picture: CGRect, size: CGSize) -> Double {
        let key = Key(settings: settings, cutout: ObjectIdentifier(subject.cutout), picture: picture, size: size, uses24Hour: ClockTime.uses24Hour)
        if let cached = entries[key] { return cached }
        if entries.count > 24 { entries.removeAll() }
        let glyphs = ClockGlyphCache.shared.glyphs(
            for: ClockGlyphBuilder.referenceDate,
            settings: settings,
            maxHeight: ClockSettings.maxHeight(for: .compact)
        )
        let scale = AmbientLayout(size: size).scale
        let clock = CGRect(
            x: (size.width - glyphs.size.width * scale) / 2,
            y: (AmbientLayout.clockTop + ClockBlock.dateHeight + ClockBlock.spacing) * scale,
            width: glyphs.size.width * scale,
            height: glyphs.size.height * scale
        )
        let covered = ClockDepth.coverage(of: glyphs, clock: clock, by: subject.grid, picture: picture)
        entries[key] = covered
        return covered
    }
}

/// The cut-out over the numerals. Outside them it would look exactly like the
/// wallpaper, so it is clipped to just around the clock.
struct DepthOverlay: View {
    let depth: ClockDepth?
    let scale: CGFloat

    /// Room for the glass's edge. Less than the gap to the date and weather.
    private static let margin: CGFloat = 10

    var body: some View {
        ZStack {
            if let depth {
                GeometryReader { geometry in
                    // Measured, not calculated, so it is exact to the pixel.
                    let origin = geometry.frame(in: .named(ClockDepth.space)).origin
                    Image(decorative: depth.cutout, scale: 1)
                        .resizable()
                        .frame(width: depth.frame.width, height: depth.frame.height)
                        .offset(x: depth.frame.minX - origin.x, y: depth.frame.minY - origin.y)
                }
                .clipped()
                .id(ObjectIdentifier(depth.cutout))
                .transition(.opacity)
            }
        }
        .padding(-Self.margin * scale)
        .animation(.easeInOut(duration: 0.35), value: depth.map { ObjectIdentifier($0.cutout) })
        .allowsHitTesting(false)
    }
}
