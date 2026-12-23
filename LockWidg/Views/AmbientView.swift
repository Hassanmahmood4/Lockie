import SwiftUI

/// Everything AmbientView reads. Shared by every host.
@MainActor
struct AmbientServices {
    let spotify: any SpotifyServicing
    let wallpaper: any WallpaperServicing
    let battery: any BatteryServicing
    let weather: any WeatherServicing
    let volume: any VolumeServicing
    let settings: AppSettings
    let state: AmbientState

    func beginObserving() {
        spotify.beginObserving()
        battery.beginObserving()
        weather.beginObserving()
        wallpaper.beginObserving()
        volume.beginObserving()
    }

    func endObserving() {
        spotify.endObserving()
        battery.endObserving()
        weather.endObserving()
        wallpaper.endObserving()
        volume.endObserving()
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
                        .environment(\.playerPaused, dimmed)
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
            // The Big View: the artwork blurred across the whole screen, on
            // the lock screen too (the user's choice), with the glow drawn
            // with the players on top.
            if showsFull {
                ArtworkBackground(image: spotify.artwork, focus: bloomFocus)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Players

    /// One continuous movement, as in system apps. Reduce Motion gets a
    /// plain crossfade.
    private var transition: Animation {
        reduceMotion ? .easeInOut(duration: 0.35) : AmbientMotion.layoutChange
    }

    /// The artwork moves and the glass morphs at once; the text and buttons
    /// inside fade in on their own (see `PanelContentFade`).
    private var panelTransition: AnyTransition {
        reduceMotion ? .opacity : .identity
    }

    /// Where the big artwork sits, so the background is lightest there.
    private var bloomFocus: UnitPoint {
        let fullClock = services.settings.clock(for: .full)
        let clockBottom = ClockBlock.bottom(settings: fullClock, layout: .full, weather: services.weather, battery: services.battery)
        let side = AmbientLayout.artworkSide(clockBottom: clockBottom)
        return UnitPoint(x: 0.5, y: (AmbientLayout.artworkBottom - side / 2) / AmbientLayout.designSize.height)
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
                    let glow = side * AmbientLayout.glowScale * scale
                    let artworkCentre = (AmbientLayout.artworkBottom - side / 2) * scale

                    ArtworkGlow(image: spotify.artwork, diameter: glow)
                        .offset(y: artworkCentre - glow / 2)
                        .transition(.opacity)

                    LargeArtwork(
                        spotify: spotify,
                        scale: scale,
                        side: side,
                        artworkNamespace: artworkNamespace,
                        matchesArtwork: !reduceMotion
                    ) { setLayout(.compact) }
                    .padding(.top, (AmbientLayout.artworkBottom - side) * scale)
                    .transition(reduceMotion ? .opacity : .identity)

                    FullPlayerControls(spotify: spotify, volume: services.volume, scale: scale, glassNamespace: glassNamespace)
                        .padding(.top, AmbientLayout.fullPanelTop * scale)
                        .transition(panelTransition)
                } else {
                    CompactPlayer(
                        spotify: spotify,
                        volume: services.volume,
                        scale: scale,
                        artworkNamespace: artworkNamespace,
                        glassNamespace: glassNamespace,
                        matchesArtwork: !reduceMotion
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
                // The desktop's colour only belongs around a picture that does
                // not fill the screen. Alone, it would flash while loading.
                wallpaper.image == nil ? Color.black : Color(nsColor: wallpaper.fillColor)
                if let image = wallpaper.image {
                    Group {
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
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: wallpaper.image.map { ObjectIdentifier($0) })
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
            volume: FakeVolumeService(),
            settings: settings,
            state: AmbientState(settings: settings)
        ),
        context: .preview
    )
    .frame(width: 1440, height: 900)
}
#endif
