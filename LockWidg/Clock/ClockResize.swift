import CoreGraphics

/// How the editor's corner handle and arrow keys change the clock.
enum ClockResize {
    /// Size changes per arrow key press.
    static let sizeStep: Double = 2
    /// Stretch height factor changes per arrow key press.
    static let heightStep: Double = 0.05

    /// - Parameters:
    ///   - start: the settings when the drag began.
    ///   - startSize: the clock's outline size when the drag began, in design points.
    ///   - translation: the drag so far, in design points.
    /// The clock stays centred, so a sideways drag of 1 point widens it by 2.
    /// With Stretch, dragging up or down changes the height on its own; other
    /// styles scale in proportion and ignore vertical movement.
    static func resized(
        _ start: ClockSettings,
        startSize: CGSize,
        translation: CGSize,
        layout: PlayerLayout
    ) -> ClockSettings {
        var result = start
        if startSize.width > 0 {
            let width = max(startSize.width + 2 * translation.width, 1)
            result.size = start.size * Double(width / startSize.width)
        }
        result = result.clamped(for: layout)

        if start.style == .stretch {
            let targetHeight = startSize.height + translation.height
            result.height = heightFactor(forTotalHeight: targetHeight, settings: result)
        }
        return result.clamped(for: layout)
    }

    /// The Stretch height factor that gives this stroked height.
    static func heightFactor(forTotalHeight total: CGFloat, settings: ClockSettings) -> Double {
        let size = CGFloat(settings.size)
        let digitWidth = 0.36 * size
        let thickness = digitWidth * (0.13 + 0.0036 * CGFloat(settings.thickness))
        let factor = (total - thickness) / (0.72 * size)
        return Double(factor).clamped(to: ClockSettings.heightRange)
    }

    enum Key {
        case left, right, up, down
    }

    /// Left and right change size; up and down change Stretch height.
    static func stepped(_ settings: ClockSettings, key: Key, layout: PlayerLayout) -> ClockSettings {
        var result = settings
        switch key {
        case .right: result.size += sizeStep
        case .left: result.size -= sizeStep
        case .up where settings.style == .stretch: result.height -= heightStep
        case .down where settings.style == .stretch: result.height += heightStep
        case .up: result.size += sizeStep
        case .down: result.size -= sizeStep
        }
        return result.clamped(for: layout)
    }
}
