import CoreGraphics
import Foundation
import SwiftUI

/// An analog clock with minimal markers, as one outline so it can take glass.
enum DialClock {
    static func glyphs(for date: Date, diameter: CGFloat, calendar: Calendar = .autoupdatingCurrent) -> ClockGlyphs {
        let radius = diameter / 2
        let center = CGPoint(x: radius, y: radius)
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minute = CGFloat(components.minute ?? 0)
        let hour = CGFloat((components.hour ?? 0) % 12) + minute / 60

        let centre = CGMutablePath()

        // Markers at 12, 3, 6 and 9, with small dots between.
        for index in 0..<12 {
            let angle = CGFloat(index) / 12 * 2 * .pi
            let outer = radius * 0.94
            let inner = index % 3 == 0 ? radius * 0.80 : radius * 0.92
            centre.move(to: point(center, radius: inner, angle: angle))
            centre.addLine(to: point(center, radius: outer, angle: angle))
        }
        let markers = centre.copy(strokingWithWidth: diameter * 0.03, lineCap: .round, lineJoin: .round, miterLimit: 10)

        let hands = CGMutablePath()
        hands.move(to: center)
        hands.addLine(to: point(center, radius: radius * 0.50, angle: hour / 12 * 2 * .pi))
        let hourHand = hands.copy(strokingWithWidth: diameter * 0.06, lineCap: .round, lineJoin: .round, miterLimit: 10)

        let minutePath = CGMutablePath()
        minutePath.move(to: center)
        minutePath.addLine(to: point(center, radius: radius * 0.78, angle: minute / 60 * 2 * .pi))
        let minuteHand = minutePath.copy(strokingWithWidth: diameter * 0.04, lineCap: .round, lineJoin: .round, miterLimit: 10)

        let combined = CGMutablePath()
        combined.addPath(markers)
        combined.addPath(hourHand)
        combined.addPath(minuteHand)

        return ClockGlyphs(path: Path(combined.normalized()), size: CGSize(width: diameter, height: diameter))
    }

    /// Angle 0 points to 12, turning clockwise, y down.
    private static func point(_ center: CGPoint, radius: CGFloat, angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }
}
