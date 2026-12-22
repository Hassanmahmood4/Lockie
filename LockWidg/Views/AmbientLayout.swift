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
    static let compactPanelSize = CGSize(width: 340, height: 160)
    static let compactPanelRadius: CGFloat = 30
    /// The bottom edge (716) sits just above the system's lock screen
    /// message, which starts near 741.
    static let compactPanelTop: CGFloat = 556
    /// How dark the clear glass of both player panels is. Lower shows more
    /// of the wallpaper.
    static let panelTint: Double = 0.2
    /// Stays above the password field.
    static let compactPanelMaxTop: CGFloat = 572
    static let thumbnailSide: CGFloat = 62

    // Full artwork view
    static let artworkBottom: CGFloat = 550
    static let artworkMaxSide: CGFloat = 380
    static let artworkMinSide: CGFloat = 200
    static let fullPanelSize = CGSize(width: 340, height: 142)
    static let fullPanelRadius: CGFloat = 34
    static let fullPanelTop: CGFloat = 574
    static let backgroundDim: Double = 0.36

    /// On the lock screen the full artwork background leaves a soft oval
    /// clear around the system message (near 741), picture and password
    /// prompt (down to about 880), so they show the real lock screen.
    /// The feathered edge starts at 718, just below the controls panel (716).
    static let loginSpotCenterY: CGFloat = 818
    static let loginSpotRadius = CGSize(width: 200, height: 72)
    /// How far the edge of the oval fades.
    static let loginSpotFeather: CGFloat = 28

    let size: CGSize

    /// min(width / 1440, height / 900).
    var scale: CGFloat {
        min(size.width / Self.designSize.width, size.height / Self.designSize.height)
    }

    /// The compact panel moves down when the clock is tall, but never below
    /// 572. `clockBottom` is in design points.
    static func compactPanelTop(clockBottom: CGFloat) -> CGFloat {
        min(max(compactPanelTop, clockBottom + clockGap), compactPanelMaxTop)
    }

    /// About 380, shrinking as the clock grows, never below 200. The bottom
    /// edge stays at 600.
    static func artworkSide(clockBottom: CGFloat) -> CGFloat {
        min(max(artworkBottom - clockGap - clockBottom, artworkMinSide), artworkMaxSide)
    }
}
