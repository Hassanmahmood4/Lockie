import CoreGraphics

/// The measurements from the design, in points for a 1440 x 900 screen.
/// Multiply by `scale` for the real screen.
struct AmbientLayout: Equatable, Sendable {
    static let designSize = CGSize(width: 1440, height: 900)

    // Clock block
    static let clockTop: CGFloat = 64
    /// Space between the clock block and the player below it.
    static let clockGap: CGFloat = 28

    // Compact player
    static let compactPanelSize = CGSize(width: 340, height: 182)
    static let compactPanelRadius: CGFloat = 30
    /// The bottom edge (716) sits just above the system's lock screen
    /// message, which starts near 741.
    static let compactPanelTop: CGFloat = 534
    /// How dark the clear glass of both player panels is. Lower shows more
    /// of the wallpaper.
    static let panelTint: Double = 0.2
    /// Stays above the password field.
    static let compactPanelMaxTop: CGFloat = 550
    static let thumbnailSide: CGFloat = 62

    // Full artwork view
    static let artworkBottom: CGFloat = 528
    static let artworkMaxSide: CGFloat = 380
    static let artworkMinSide: CGFloat = 200
    static let fullPanelSize = CGSize(width: 340, height: 164)
    static let fullPanelRadius: CGFloat = 34
    static let fullPanelTop: CGFloat = 552
    /// The Big View's blurred background is dimmed less around the artwork
    /// and more towards the edges of the screen.
    static let backgroundCentreDim: Double = 0.18
    static let backgroundEdgeDim: Double = 0.55
    /// The artwork's glow, as a multiple of the artwork's side.
    static let glowScale: CGFloat = 2.4

    let size: CGSize

    /// min(width / 1440, height / 900).
    var scale: CGFloat {
        min(size.width / Self.designSize.width, size.height / Self.designSize.height)
    }

    /// The compact panel moves down when the clock is tall, but never below
    /// 550. `clockBottom` is in design points.
    static func compactPanelTop(clockBottom: CGFloat) -> CGFloat {
        min(max(compactPanelTop, clockBottom + clockGap), compactPanelMaxTop)
    }

    /// About 380, shrinking as the clock grows, never below 200. The bottom
    /// edge stays at 528.
    static func artworkSide(clockBottom: CGFloat) -> CGFloat {
        min(max(artworkBottom - clockGap - clockBottom, artworkMinSide), artworkMaxSide)
    }
}
