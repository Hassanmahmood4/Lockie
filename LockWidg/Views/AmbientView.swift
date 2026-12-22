import SwiftUI

/// Everything AmbientView reads. Shared by every host.
@MainActor
struct AmbientServices {
    let spotify: any SpotifyServicing
    let wallpaper: any WallpaperServicing
    let battery: any BatteryServicing
    let weather: any WeatherServicing
    let settings: AppSettings
    let state: AmbientState

    func beginObserving() {
        spotify.beginObserving()
        battery.beginObserving()
        weather.beginObserving()
        wallpaper.refresh()
    }

    func endObserving() {
        spotify.endObserving()
        battery.endObserving()
        weather.endObserving()
    }
}

enum AmbientContext {
    /// Full screen on the unlocked Mac: draws the wallpaper itself.
    case overlay
    /// On the lock screen: the system wallpaper shows through.
    case lockScreen
    /// Small live copy in Settings.
    case preview
}

/// Draws the full-screen view. Knows nothing about windows: OverlayWindow and
/// LockScreenHost both host it.
struct AmbientView: View {
    let services: AmbientServices
    let context: AmbientContext
    /// Settings and the editor show one layout regardless of the last one used.
    var forcedLayout: PlayerLayout?

    @Namespace private var artworkNamespace
    @Namespace private var glassNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set while the artwork flies back into the small player.
    @State private var landing = false

    private var spotify: any SpotifyServicing { services.spotify }
    private var state: AmbientState { services.state }

    var body: some View {
        GeometryReader { geometry in
            let layout = AmbientLayout(size: geometry.size)
            let scale = layout.scale
            let mode = state.mode(for: spotify.playback, authorization: spotify.authorization)
            let playerLayout = forcedLayout ?? state.playerLayout
            let showsFull = mode != .clock && playerLayout == .full
            // When only the clock shows, a forced Big View still previews its own clock.
            let clockLayout: PlayerLayout = showsFull || (mode == .clock && forcedLayout == .full) ? .full : .compact
            let clockSettings = services.settings.clock(for: clockLayout)
            let clockBottom = ClockBlock.bottom(
                settings: clockSettings,
                layout: clockLayout,
                weather: services.weather,
                battery: services.battery
            )

            ZStack(alignment: .top) {
                background(showsFull: showsFull, scale: scale, bloomCenter: bloomCenter(size: geometry.size, scale: scale))

                ClockBlock(
                    settings: clockSettings,
                    layout: clockLayout,
                    tint: spotify.artworkTint ?? .white,
                    wallpaperTint: services.wallpaper.tint ?? .white,
                    weather: services.weather,
                    battery: services.battery,
                    scale: scale
                )
                .id(clockLayout)
                // The clock gently shrinks or grows as it swaps to the other
                // view's look, instead of simply cutting.
                .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .top).combined(with: .opacity))
                .padding(.top, AmbientLayout.clockTop * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if case .player(let dimmed) = mode {
                    players(showsFull: showsFull, clockBottom: clockBottom, scale: scale)
                        .opacity(dimmed ? 0.5 : 1)
                        .animation(.easeInOut(duration: 0.4), value: dimmed)
                        .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(.easeInOut(duration: 0.5), value: mode)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onChange(of: spotify.playback.state, initial: true) { _, newState in
            state.playbackStateChanged(newState)
        }
    }

    // MARK: Background

    @ViewBuilder
    private func background(showsFull: Bool, scale: CGFloat, bloomCenter: UnitPoint) -> some View {
        ZStack {
            if context != .lockScreen {
                WallpaperView(wallpaper: services.wallpaper)
            }
            if showsFull {
                // Fills the whole screen, on the lock screen too, at the
                // user's request: the system login items are hidden under it,
                // but typing and Touch ID still reach them.
                ArtworkBackground(image: spotify.artwork, scale: scale)
                    .transition(reduceMotion ? .opacity : .bloom(from: bloomCenter))
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Players

    /// A soft spring with a slight settle at the end. Reduce Motion gets a
    /// plain crossfade.
    private var transition: Animation {
        reduceMotion ? .easeInOut(duration: 0.35) : .spring(duration: 0.6, bounce: 0.14)
    }

    /// The artwork moves and the glass morphs at once; the text and buttons
    /// inside fade in on their own (see `PanelContentFade`).
    private var panelTransition: AnyTransition {
        reduceMotion ? .opacity : .identity
    }

    @discardableResult
    private func setLayout(_ layout: PlayerLayout) -> Bool {
        guard forcedLayout == nil else { return false }
        landing = layout == .compact && !reduceMotion
        withAnimation(transition) { state.playerLayout = layout }
        return true
    }

    /// Where the big artwork sits, so the blurred background blooms out of it.
    private func bloomCenter(size: CGSize, scale: CGFloat) -> UnitPoint {
        let fullClock = services.settings.clock(for: .full)
        let clockBottom = ClockBlock.bottom(settings: fullClock, layout: .full, weather: services.weather, battery: services.battery)
        let side = AmbientLayout.artworkSide(clockBottom: clockBottom)
        let centreY = (AmbientLayout.artworkBottom - side / 2) * scale
        return UnitPoint(x: 0.5, y: centreY / max(size.height, 1))
    }

    @ViewBuilder
    private func players(showsFull: Bool, clockBottom: CGFloat, scale: CGFloat) -> some View {
        GlassEffectContainer(spacing: 40 * scale) {
            ZStack(alignment: .top) {
                if showsFull {
                    let side = AmbientLayout.artworkSide(clockBottom: clockBottom)

                    LargeArtwork(
                        spotify: spotify,
                        scale: scale,
                        side: side,
                        artworkNamespace: artworkNamespace,
                        matchesArtwork: !reduceMotion
                    ) { setLayout(.compact) }
                    .padding(.top, (AmbientLayout.artworkBottom - side) * scale)
                    .transition(reduceMotion ? .opacity : .identity)

                    FullPlayerControls(spotify: spotify, scale: scale, glassNamespace: glassNamespace)
                        .padding(.top, AmbientLayout.fullPanelTop * scale)
                        .transition(panelTransition)
                } else {
                    CompactPlayer(
                        spotify: spotify,
                        scale: scale,
                        artworkNamespace: artworkNamespace,
                        glassNamespace: glassNamespace,
                        matchesArtwork: !reduceMotion,
                        landsLifted: landing,
                        onLanded: { landing = false }
                    ) { setLayout(.full) }
                    .padding(.top, AmbientLayout.compactPanelTop(clockBottom: clockBottom) * scale)
                    .transition(panelTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// The desktop picture, fitted the way macOS fits it.
struct WallpaperView: View {
    let wallpaper: any WallpaperServicing

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(nsColor: wallpaper.fillColor)
                if let image = wallpaper.image {
                    switch wallpaper.scaling {
                    case .fill:
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    case .fit:
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    case .stretch:
                        Image(decorative: image, scale: 1)
                            .resizable()
                    case .center:
                        Image(decorative: image, scale: NSScreen.screens.first?.backingScaleFactor ?? 2)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

#if DEBUG
#Preview {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "preview")!)
    AmbientView(
        services: AmbientServices(
            spotify: FakeSpotifyService(),
            wallpaper: WallpaperService(),
            battery: FakeBatteryService(),
            weather: FakeWeatherService(),
            settings: settings,
            state: AmbientState(settings: settings)
        ),
        context: .preview
    )
    .frame(width: 1440, height: 900)
}
#endif


// MARK: Bloom

/// Reveals a view as a soft circle growing out of one point, so the blurred
/// background spreads outward from the big artwork.
private struct BloomMask: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let center: UnitPoint

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let reach = hypot(proxy.size.width, proxy.size.height)
                RadialGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.7),
                        .init(color: .clear, location: 1),
                    ],
                    center: center,
                    startRadius: 0,
                    endRadius: max(reach * progress, 1)
                )
            }
        }
    }
}

extension AnyTransition {
    static func bloom(from center: UnitPoint) -> AnyTransition {
        .modifier(
            active: BloomMask(progress: 0.08, center: center),
            identity: BloomMask(progress: 1, center: center)
        )
        .combined(with: .opacity)
    }
}
