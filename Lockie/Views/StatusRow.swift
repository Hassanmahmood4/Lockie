import SwiftUI

/// Weather and battery, side by side.
struct StatusRow: View {
    let settings: ClockSettings
    let weather: any WeatherServicing
    let battery: any BatteryServicing
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 16 * scale) {
            if settings.showsWeather, let report = weather.report {
                WeatherSummary(report: report, scale: scale)
                    .transition(.opacity)
            }
            if settings.showsBattery && battery.hasBattery {
                BatteryIndicator(level: battery.level, isCharging: battery.isCharging, scale: scale)
            }
        }
        .font(.system(size: 17 * scale, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
    }
}

/// Symbol, temperature, condition, and high and low.
struct WeatherSummary: View {
    let report: WeatherReport
    let scale: CGFloat

    var body: some View {
        let condition = report.condition
        HStack(spacing: 6 * scale) {
            Image(systemName: condition.symbol)
                .symbolRenderingMode(.hierarchical)
            Text(Self.degrees(report.temperature))
                .monospacedDigit()
            Text(condition.title)
                .foregroundStyle(.white.opacity(0.75))
            Text("H:\(Self.degrees(report.high)) L:\(Self.degrees(report.low))")
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.75))
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(condition.title), \(Self.degrees(report.temperature)), high \(Self.degrees(report.high)), low \(Self.degrees(report.low))"
        )
    }

    static func degrees(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }
}

/// A small ring with the percentage.
struct BatteryIndicator: View {
    let level: Int
    let isCharging: Bool
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 6 * scale) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.25), lineWidth: 2.5 * scale)
                Circle()
                    .trim(from: 0, to: CGFloat(level.clamped(to: 0...100)) / 100)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 2.5 * scale, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8 * scale, weight: .bold))
                }
            }
            .frame(width: 17 * scale, height: 17 * scale)

            Text("\(level)%")
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(level) percent\(isCharging ? ", charging" : "")")
    }

    private var ringColor: Color {
        if isCharging { return .green }
        return level <= 20 ? .red : .white
    }
}
