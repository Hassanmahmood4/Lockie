import SwiftUI

/// The clock numerals: Liquid Glass in the numerals' own shape, with the clock
/// colour layered over it at the frost opacity. Solid when the user asks, or
/// when Reduce Transparency or Increase Contrast is on.
struct ClockFace: View {
    let glyphs: ClockGlyphs
    let settings: ClockSettings
    let color: Color
    let scale: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// Dial has no frost setting; it uses this fixed value.
    static let dialFrost: Double = 55

    var body: some View {
        let shape = GlyphShape(glyphs: glyphs)
        let solid = settings.material == .solid || reduceTransparency || contrast == .increased

        Group {
            if solid {
                shape.fill(color)
            } else {
                shape.fill(color.opacity(Self.frostOpacity(settings.style.usesFrost ? settings.frost : Self.dialFrost)))
                    .background {
                        Color.clear.glassEffect(.clear, in: shape)
                    }
            }
        }
        .frame(width: glyphs.size.width * scale, height: glyphs.size.height * scale)
        .animation(.easeInOut(duration: 0.6), value: color)
    }

    /// 0 shows clear glass with a trace of colour; 100 is nearly solid.
    static func frostOpacity(_ frost: Double) -> Double {
        0.06 + 0.9 * frost.clamped(to: 0...100) / 100
    }
}

/// Date, time, then weather and battery. In the full artwork view, weather
/// and battery sit beside the date on one line.
struct ClockBlock: View {
    let settings: ClockSettings
    let layout: PlayerLayout
    let tint: Color
    var wallpaperTint: Color = .white
    let weather: any WeatherServicing
    let battery: any BatteryServicing
    let scale: CGFloat
    /// The wallpaper's subject, drawn over the numerals only, so the date,
    /// weather and battery always stay readable.
    var depth: ClockDepth?

    // Design points.
    static let dateHeight: CGFloat = 26
    static let spacing: CGFloat = 12
    static let statusHeight: CGFloat = 24

    var body: some View {
        TimelineView(.everyMinute) { context in
            let glyphs = ClockGlyphCache.shared.glyphs(
                for: context.date,
                settings: settings,
                maxHeight: ClockSettings.maxHeight(for: layout)
            )

            VStack(spacing: Self.spacing * scale) {
                HStack(spacing: 14 * scale) {
                    Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.system(size: 21 * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    if layout == .full {
                        StatusRow(settings: settings, weather: weather, battery: battery, scale: scale)
                    }
                }
                .frame(height: Self.dateHeight * scale)

                ClockFace(glyphs: glyphs, settings: settings, color: color, scale: scale)
                    .overlay { DepthOverlay(depth: depth, scale: scale) }
                    .accessibilityElement()
                    .accessibilityLabel(Text(context.date, format: .dateTime.hour().minute()))

                if layout == .compact && Self.showsStatusRow(settings: settings, weather: weather, battery: battery) {
                    StatusRow(settings: settings, weather: weather, battery: battery, scale: scale)
                        .frame(height: Self.statusHeight * scale)
                }
            }
        }
    }

    private var color: Color {
        settings.color.color(
            automatic: layout == .full ? tint : .white,
            wallpaper: wallpaperTint,
            custom: settings.customColor.color
        )
    }

    static func showsStatusRow(settings: ClockSettings, weather: any WeatherServicing, battery: any BatteryServicing) -> Bool {
        (settings.showsBattery && battery.hasBattery) || (settings.showsWeather && weather.report != nil)
    }

    /// The block's bottom edge in design points, for placing the players.
    @MainActor
    static func bottom(settings: ClockSettings, layout: PlayerLayout, weather: any WeatherServicing, battery: any BatteryServicing) -> CGFloat {
        let glyphs = ClockGlyphCache.shared.glyphs(
            for: ClockGlyphBuilder.referenceDate,
            settings: settings,
            maxHeight: ClockSettings.maxHeight(for: layout)
        )
        var bottom = AmbientLayout.clockTop + dateHeight + spacing + glyphs.size.height
        if layout == .compact && showsStatusRow(settings: settings, weather: weather, battery: battery) {
            bottom += spacing + statusHeight
        }
        return bottom
    }
}

/// Outlines are rebuilt at most once a minute per setting.
@MainActor
final class ClockGlyphCache {
    static let shared = ClockGlyphCache()

    private struct Key: Hashable {
        var settings: ClockSettings
        var maxHeight: CGFloat
        var minute: Int
        var uses24Hour: Bool
    }

    private var entries: [Key: ClockGlyphs] = [:]

    func glyphs(for date: Date, settings: ClockSettings, maxHeight: CGFloat) -> ClockGlyphs {
        let uses24Hour = ClockTime.uses24Hour
        let key = Key(
            settings: settings,
            maxHeight: maxHeight,
            minute: Int(date.timeIntervalSinceReferenceDate / 60),
            uses24Hour: uses24Hour
        )
        if let cached = entries[key] { return cached }
        if entries.count > 24 { entries.removeAll() }
        let glyphs = ClockGlyphBuilder.glyphs(for: date, settings: settings, maxHeight: maxHeight, uses24Hour: uses24Hour)
        entries[key] = glyphs
        return glyphs
    }
}
