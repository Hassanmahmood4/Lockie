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
                background(showsFull: showsFull, scale: scale)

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
                .transition(.opacity)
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
    private func background(showsFull: Bool, scale: CGFloat) -> some View {
        ZStack {
            if context != .lockScreen {
                WallpaperView(wallpaper: services.wallpaper)
            }
            if showsFull {
                ArtworkBackground(image: spotify.artwork, scale: scale)
                    .mask {
                        if context == .lockScreen {
                            LoginSpotlightMask(scale: scale)
                        } else {
                            Rectangle()
                        }
                    }
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Players

    private var transition: Animation {
        reduceMotion ? .easeInOut(duration: 0.35) : .smooth(duration: 0.55)
    }

    private func setLayout(_ layout: PlayerLayout) {
        guard forcedLayout == nil else { return }
        withAnimation(transition) { state.playerLayout = layout }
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
                        .transition(.opacity)
                } else {
                    CompactPlayer(
                        spotify: spotify,
                        scale: scale,
                        artworkNamespace: artworkNamespace,
                        glassNamespace: glassNamespace,
                        matchesArtwork: !reduceMotion
                    ) { setLayout(.full) }
                    .padding(.top, AmbientLayout.compactPanelTop(clockBottom: clockBottom) * scale)
                    .transition(.opacity)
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

/// Covers the whole screen except a soft oval around the system's lock screen
/// message, picture and password prompt, so they are never hidden.
private struct LoginSpotlightMask: View {
    let scale: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let feather = AmbientLayout.loginSpotFeather * scale
            let radiusX = AmbientLayout.loginSpotRadius.width * scale + feather
            let radiusY = AmbientLayout.loginSpotRadius.height * scale + feather
            let solid = 1 - feather / radiusY

            ZStack {
                Color.black
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: .black, location: solid),
                            .init(color: .clear, location: 1),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: radiusY
                    ))
                    .frame(width: radiusY * 2, height: radiusY * 2)
                    .scaleEffect(x: radiusX / radiusY, y: 1)
                    .position(x: proxy.size.width / 2, y: AmbientLayout.loginSpotCenterY * scale)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
        }
    }
}
