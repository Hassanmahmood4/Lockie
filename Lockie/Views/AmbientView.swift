import SwiftUI

/// Everything AmbientView reads. Shared by every host.
@MainActor
struct AmbientServices {
    let spotify: any SpotifyServicing
    let wallpaper: any WallpaperServicing
    let depth: any DepthServicing
    let battery: any BatteryServicing
    let weather: any WeatherServicing
    let volume: any VolumeServicing
    let lyrics: any LyricsServicing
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
    @Environment(\.colorSchemeContrast) private var contrast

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
            let bigView = showsFull ? BigViewLayout(services: services, size: geometry.size).frames(for: services.settings.bigViewPlacement) : nil
            let clockBottom = ClockBlock.bottom(
                settings: clockSettings,
                layout: clockLayout,
                weather: services.weather,
                battery: services.battery
            )

            ZStack(alignment: .top) {
                background(bigView: bigView, size: geometry.size, scale: scale)

                ClockBlock(
                    settings: clockSettings,
                    layout: clockLayout,
                    tint: spotify.artworkTint ?? .white,
                    wallpaperTint: services.wallpaper.tint ?? .white,
                    weather: services.weather,
                    battery: services.battery,
                    scale: scale,
                    depth: clockLayout == .compact ? depth(size: geometry.size) : nil
                )
                .id(clockLayout)
                .transition(.opacity)
                .padding(.top, AmbientLayout.clockTop * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if case .player(let dimmed) = mode {
                    players(bigView: bigView, clockBottom: clockBottom, scale: scale)
                        .environment(\.playerPaused, dimmed)
                        .transition(.opacity)
                    if let frame = bigView?.lyrics, let lyrics = shownLyrics {
                        LyricsView(lyrics: lyrics, playback: spotify.playback, settings: services.settings.lyrics, color: lyricsColor, scale: scale, movesItself: context == .lockScreen)
                            .padding(.top, frame.minY * scale)
                            .offset(x: frame.midX * scale)
                            .environment(\.playerPaused, dimmed)
                            .transition(.opacity)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .coordinateSpace(.named(ClockDepth.space))
            .animation(.easeInOut(duration: 0.5), value: mode)
            .animation(.easeInOut(duration: 0.4), value: shownLyrics?.trackID)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .task(id: depthImage.map { ObjectIdentifier($0) }) { services.depth.prepare(depthImage) }
        .task(id: lyricsTrack?.id) {
            if let track = lyricsTrack { await services.lyrics.load(for: track) }
        }
    }

    // MARK: Depth

    /// Off with Increase Contrast, as nothing should cover the time then.
    private func depth(size: CGSize) -> ClockDepth? {
        guard contrast != .increased, context != .lockScreen || services.wallpaper.matchesLockScreen,
              case .shown(let depth) = ClockDepth.status(services: services, size: size)
        else { return nil }
        return depth
    }

    /// The picture to find a subject in. Nil while Depth is off, so Vision
    /// only runs when it is needed.
    private var depthImage: CGImage? {
        services.settings.compactClock.showsDepth ? services.wallpaper.image : nil
    }

    // MARK: Lyrics

    /// The song to find lyrics for: only while the Big View shows it.
    private var lyricsTrack: SpotifyTrack? {
        guard services.settings.showLyrics, (forcedLayout ?? state.playerLayout) == .full,
              state.mode(for: spotify.playback, authorization: spotify.authorization) != .clock
        else { return nil }
        return spotify.playback.track
    }

    private var shownLyrics: Lyrics? {
        guard let track = lyricsTrack, let lyrics = services.lyrics.lyrics, lyrics.trackID == track.id else { return nil }
        return lyrics
    }

    private var lyricsColor: Color {
        switch services.settings.lyrics.color {
        case .white: return .white
        case .artwork: return spotify.artworkTint ?? .white
        case .clock:
            let clock = services.settings.clock(for: .full)
            return clock.color.color(automatic: spotify.artworkTint ?? .white, wallpaper: services.wallpaper.tint ?? .white, custom: clock.customColor.color)
        }
    }

    // MARK: Background

    @ViewBuilder
    private func background(bigView: BigViewLayout.Frames?, size: CGSize, scale: CGFloat) -> some View {
        ZStack {
            if context != .lockScreen {
                WallpaperView(wallpaper: services.wallpaper)
            }
            // The Big View: the artwork blurred across the whole screen, on
            // the lock screen too (the user's choice), with the glow drawn
            // with the players on top.
            if let artwork = bigView?.artwork {
                // Lightest where the big artwork sits.
                ArtworkBackground(image: spotify.artwork, focus: UnitPoint(
                    x: 0.5 + artwork.midX * scale / max(size.width, 1),
                    y: artwork.midY * scale / max(size.height, 1)
                ))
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

    private func setLayout(_ layout: PlayerLayout) {
        guard forcedLayout == nil else { return }
        withAnimation(transition) { state.playerLayout = layout }
    }

    @ViewBuilder
    private func players(bigView: BigViewLayout.Frames?, clockBottom: CGFloat, scale: CGFloat) -> some View {
        GlassEffectContainer(spacing: 40 * scale) {
            ZStack(alignment: .top) {
                if let bigView {
                    let side = bigView.artwork.width
                    let glow = side * AmbientLayout.glowScale * scale

                    ArtworkGlow(image: spotify.artwork, diameter: glow)
                        .offset(x: bigView.artwork.midX * scale, y: bigView.artwork.midY * scale - glow / 2)
                        .transition(.opacity)

                    LargeArtwork(
                        spotify: spotify,
                        scale: scale,
                        side: side,
                        artworkNamespace: artworkNamespace,
                        matchesArtwork: !reduceMotion
                    ) { setLayout(.compact) }
                    .padding(.top, bigView.artwork.minY * scale)
                    .offset(x: bigView.artwork.midX * scale)
                    .transition(reduceMotion ? .opacity : .identity)

                    FullPlayerControls(spotify: spotify, volume: services.volume, scale: scale, glassNamespace: glassNamespace)
                        .padding(.top, bigView.panel.minY * scale)
                        .offset(x: bigView.panel.midX * scale)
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
            depth: FakeDepthService(),
            battery: FakeBatteryService(),
            weather: FakeWeatherService(),
            volume: FakeVolumeService(),
            lyrics: FakeLyricsService(),
            settings: settings,
            state: AmbientState(settings: settings)
        ),
        context: .preview
    )
    .frame(width: 1440, height: 900)
}
#endif
