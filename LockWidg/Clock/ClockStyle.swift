import SwiftUI

enum ClockStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case stretch
    case serif
    case tall
    case quiet
    case stack
    case dial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .stretch: "Stretch"
        case .serif: "Serif"
        case .tall: "Tall"
        case .quiet: "Quiet"
        case .stack: "Stack"
        case .dial: "Dial"
        }
    }

    /// Height and Thickness apply to Stretch only.
    var usesHeightAndThickness: Bool { self == .stretch }
    /// Frost does not apply to Dial.
    var usesFrost: Bool { self != .dial }
}

enum ClockMaterial: String, Codable, CaseIterable, Identifiable, Sendable {
    case glass
    case solid

    var id: String { rawValue }
    var title: String { self == .glass ? "Glass" : "Solid" }
}

enum ClockColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case white
    case amber
    case coral
    case sky
    case lilac
    /// A soft tint taken from the wallpaper. Small Player only.
    case wallpaper

    var id: String { rawValue }

    /// The choices offered for each view. The wallpaper is hidden behind the
    /// artwork in the full view, so its tint is offered only in the compact one.
    static func choices(for layout: PlayerLayout) -> [ClockColor] {
        layout == .compact ? allCases : allCases.filter { $0 != .wallpaper }
    }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .white: "White"
        case .amber: "Amber"
        case .coral: "Coral"
        case .sky: "Sky"
        case .lilac: "Lilac"
        case .wallpaper: "Wallpaper"
        }
    }

    /// Automatic is white in the compact view and tinted by the artwork in
    /// the full view.
    func color(automatic: Color, wallpaper: Color = .white) -> Color {
        switch self {
        case .automatic: automatic
        case .wallpaper: wallpaper
        case .white: .white
        case .amber: Color(red: 1.0, green: 0.78, blue: 0.40)
        case .coral: Color(red: 1.0, green: 0.55, blue: 0.48)
        case .sky: Color(red: 0.55, green: 0.80, blue: 1.0)
        case .lilac: Color(red: 0.80, green: 0.70, blue: 1.0)
        }
    }
}

/// One view's clock: the compact player and the full artwork view each keep
/// their own.
struct ClockSettings: Codable, Hashable, Sendable {
    var style: ClockStyle = .standard
    var size: Double
    /// 1 to 3. Stretch only.
    var height: Double = 1
    /// 0 to 100. Stretch only.
    var thickness: Double = 40
    /// 0 is clear glass, 100 nearly solid.
    var frost: Double = 30
    var material: ClockMaterial = .glass
    var color: ClockColor = .automatic
    var showsWeather = true
    var showsBattery = true

    static let compactDefault = ClockSettings(size: 160)
    static let fullDefault = ClockSettings(size: 120)

    static let compactSizeRange: ClosedRange<Double> = 110...300
    static let fullSizeRange: ClosedRange<Double> = 100...220
    static let heightRange: ClosedRange<Double> = 1...3
    static let thicknessRange: ClosedRange<Double> = 0...100
    static let frostRange: ClosedRange<Double> = 0...100

    /// The tallest the clock may be, in design points.
    static let compactMaxHeight: CGFloat = 386
    static let fullMaxHeight: CGFloat = 300

    init(size: Double) {
        self.size = size
    }

    static func sizeRange(for layout: PlayerLayout) -> ClosedRange<Double> {
        layout == .compact ? compactSizeRange : fullSizeRange
    }

    static func maxHeight(for layout: PlayerLayout) -> CGFloat {
        layout == .compact ? compactMaxHeight : fullMaxHeight
    }

    static func defaults(for layout: PlayerLayout) -> ClockSettings {
        layout == .compact ? compactDefault : fullDefault
    }

    /// Keeps every value in range, for example after loading old settings.
    func clamped(for layout: PlayerLayout) -> ClockSettings {
        var copy = self
        copy.size = size.clamped(to: Self.sizeRange(for: layout))
        copy.height = height.clamped(to: Self.heightRange)
        copy.thickness = thickness.clamped(to: Self.thicknessRange)
        copy.frost = frost.clamped(to: Self.frostRange)
        return copy
    }

    // Missing keys fall back to defaults, so new settings never break old data.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = ClockSettings(size: 160)
        size = try container.decodeIfPresent(Double.self, forKey: .size) ?? fallback.size
        style = (try? container.decodeIfPresent(ClockStyle.self, forKey: .style)) ?? fallback.style
        height = try container.decodeIfPresent(Double.self, forKey: .height) ?? fallback.height
        thickness = try container.decodeIfPresent(Double.self, forKey: .thickness) ?? fallback.thickness
        frost = try container.decodeIfPresent(Double.self, forKey: .frost) ?? fallback.frost
        material = (try? container.decodeIfPresent(ClockMaterial.self, forKey: .material)) ?? fallback.material
        color = (try? container.decodeIfPresent(ClockColor.self, forKey: .color)) ?? fallback.color
        showsWeather = try container.decodeIfPresent(Bool.self, forKey: .showsWeather) ?? fallback.showsWeather
        showsBattery = try container.decodeIfPresent(Bool.self, forKey: .showsBattery) ?? fallback.showsBattery
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Hours and minutes in the system's 12 or 24 hour setting.
enum ClockTime {
    static var uses24Hour: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .autoupdatingCurrent) ?? ""
        return !format.contains("a")
    }

    static func parts(of date: Date, uses24Hour: Bool, calendar: Calendar = .autoupdatingCurrent) -> (hours: String, minutes: String) {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        var hour = components.hour ?? 0
        if !uses24Hour {
            hour %= 12
            if hour == 0 { hour = 12 }
        }
        return (String(hour), String(format: "%02d", components.minute ?? 0))
    }
}
