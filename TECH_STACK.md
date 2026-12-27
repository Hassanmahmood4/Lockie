# Lockie: tech stack and how it works

A short reference for anyone, human or AI, picking up this project. The full product spec and rules are in `CLAUDE.md`; read that first. This file explains what the code is built with and where things live.

## What the app is

A native macOS app that lives only in the menu bar, with no Dock icon. It shows a Spotify player and a Liquid Glass clock:

- full screen on the unlocked Mac (menu bar, global shortcut or idle start), and
- on the lock screen, when the Mac locks.

## Platform and tools

| Area | Choice |
| --- | --- |
| OS | macOS 26 or later, Apple silicon only (developed on macOS 27.2) |
| Xcode | 27.3, macOS 27.3 SDK |
| Language | Swift 6, strict concurrency `complete`, warnings treated as errors |
| UI | SwiftUI, with AppKit for windows (`NSWindow`, `NSHostingView`) |
| Project file | XcodeGen: edit `project.yml`, never the `.xcodeproj` |
| Tests | Swift Testing (`@Test`, `#expect`), target `LockieTests` |
| Dependency | SkyLightWindow, pinned to exactly 1.0.0 (MIT), lock screen only |
| Signing | Ad hoc by default, or your own certificate in `Config/Local.xcconfig` (ignored by Git). Releases are ad hoc until there is a Developer ID. Hardened Runtime on, App Sandbox off |
| Bundle ID | `io.github.hassanmahmood4.lockie` |

Info.plist: `LSUIElement` true (menu bar only) and `NSAppleEventsUsageDescription`. Entitlement: `com.apple.security.automation.apple-events`.

## Build, test, run

```bash
xcodegen generate
xcodebuild -project Lockie.xcodeproj -scheme Lockie -configuration Debug -derivedDataPath build build
xcodebuild -project Lockie.xcodeproj -scheme Lockie -derivedDataPath build test
open build/Build/Products/Debug/Lockie.app
```

`Tools/make-dmg.sh` builds a release and packages it as `build/release/Lockie.dmg` (`--app-only` skips the disk image).

Debug-only launch arguments, for screenshots during development:
`--show-overlay`, `--show-settings`, `--show-editor` and `--show-editor-full`, for example
`open build/Build/Products/Debug/Lockie.app --args --show-overlay`.

## Folder map

```
project.yml                 XcodeGen project
CLAUDE.md                   spec, rules, build order, lock screen findings
Lockie/
  App/        LockieApp (MenuBarExtra), AppDelegate (wires everything), GlobalShortcut (Carbon hot key)
  Services/   SpotifyService, SpotifyModels, AppleScriptRunner, ArtworkCache, ArtworkTint,
              LyricsService, LyricsModels, WeatherService, WeatherModels, BatteryService, PowerSource,
              VolumeService, WallpaperService, WallpaperStore (undocumented store), WallpaperCopies,
              WallpaperCapture, DepthService, IdleMonitor, AutoLock, LockScreenTimer,
              DisplaySleepSettings, ScreenSaverSettings
  State/      AppSettings (UserDefaults), AmbientState (player vs clock)
  Views/      AmbientView (draws everything), AmbientLayout (all measurements), BigViewLayout (movable items),
              CompactPlayer, FullArtworkView, LyricsView, PlayerControls, ArtworkImage, StatusRow
  Clock/      ClockStyle (settings model), ClockView, ClockDepth (subject in front of the clock),
              GlyphShape (Core Text outlines), StretchNumerals (drawn digits), DialClock,
              ClockResize (editor maths)
  Editor/     SettingsWindow, ClockSettingsPane, GeneralPane, ScreenEditor, BigViewArranger,
              ShortcutRecorder, CitySearchField
  Windows/    OverlayWindow (unlocked full screen, a non-activating panel), LockScreenHost (lock screen)
  Assets.xcassets/            app and menu bar icons, generated: do not edit the PNGs by hand
Config/                     signing settings
Tools/                      make-icon.swift (icons), make-dmg.sh and make-dmg-background.swift (release)
docs/images/                pictures for the README
LockieTests/              unit tests
Spikes/LockScreenTest/      throwaway app from step 1 that proved the lock screen works
```

## Architecture

- **One view, two hosts.** `AmbientView(services:context:)` draws the whole screen and knows nothing about windows. `OverlayWindowController` hosts it on the unlocked Mac, and `LockScreenHost` hosts it on the lock screen. `context` is `.overlay`, `.lockScreen` or `.preview`.
- **Services** are `@MainActor @Observable` classes behind protocols (`SpotifyServicing`, `WeatherServicing` and so on), so previews and tests use fakes. They are grouped in `AmbientServices`.
- **Observation is reference counted.** `services.beginObserving()` / `endObserving()` start and stop all timers, polling and notifications. Nothing runs while no view is visible.
- **Layout.** All sizes are design points for a 1440 x 900 screen, kept in `AmbientLayout`, and multiplied by `scale = min(width / 1440, height / 900)`.
- **Settings.** `AppSettings` is `@Observable` and saves to `UserDefaults` on every change. Each view (Small Player = `compact`, Big View = `full`) stores its own `ClockSettings`, as JSON.

## How each feature is built

### Spotify (`Services/SpotifyService.swift`, `AppleScriptRunner.swift`)
- Controls the Spotify desktop app through **Apple Events** (`NSAppleScript`) on a serial background queue. The Spotify Web API is not used.
- Checks `NSRunningApplication` for `com.spotify.client` before every script, so it never launches Spotify.
- Reads name, artist, album, artwork URL, duration (milliseconds), state, position (seconds), repeat and volume. Commands: play/pause, next, previous, set position, set repeat and set volume.
- Updates on the undocumented distributed notification `com.spotify.client.PlaybackStateChanged`, plus a full sync every 5 seconds, or 10 on battery or Low Power Mode. While playing, a small script reads only the position and volume every second (2 when saving), because the notification does not cover seeking or volume changes from other devices.
- Permission: one real script is sent when the user chooses "Allow Spotify Access", and the answer is remembered. Error -1743 means denied. Do **not** use `AEDeterminePermissionToAutomateTarget`, which hangs on macOS 27.2.
- Artwork is cached on disk (`ArtworkCache`, SHA256 names, 50 MB limit). `ArtworkTint` computes a soft colour for the Big View clock and the cover's main colour for the loop button.

### Lyrics (`Services/LyricsService.swift`, `Views/LyricsView.swift`)
- Off by default, Big View only. Timed lyrics come from **LRCLIB**, which gets the song's name, artist, album and length. No key is needed.
- Answers are cached (500 songs). The view wakes only when the line changes, and Core Animation moves the lines. On the lock screen its movement was not smooth, so there Lockie moves them itself, only during a slide.

### Depth (`Services/DepthService.swift`, `Clock/ClockDepth.swift`)
- Vision's `VNGenerateForegroundInstanceMaskRequest` cuts out the wallpaper's subject on the Mac, once per picture, off the main thread. The last 30 masks are cached.
- Small Player only. Hidden when the subject covers more than 35% of the clock's shape, with Increase Contrast, and on the lock screen for wallpapers that move or change there.

### Lock screen (`Windows/LockScreenHost.swift`)
- Uses **private APIs** through SkyLightWindow 1.0.0: `SkyLightOperator.shared.delegateView(_:toScreen:)` puts a window in a private space at level 400, above the lock screen. This is the only file that imports it.
- Lock and unlock come from the undocumented distributed notifications `com.apple.screenIsLocked` / `com.apple.screenIsUnlocked`. They **must** be observed with the selector API and `suspensionBehavior: .deliverImmediately`. The block API holds them back while the app is inactive, which it usually is when the Mac locks.
- The window never takes keyboard focus, so typing and Touch ID still reach the system password field. All windows are removed on unlock.
- macOS draws glass as a flat grey panel in a window without focus. `LockScreenWindow` overrides the undocumented `_hasActiveAppearance`, which changes only the look.
- `AutoLock` locks the Mac after a chosen time (`SACLockScreenImmediate`, private login.framework). `LockScreenTimer` then turns the display off on battery, or keeps it on with the power adapter.
- macOS draws its lock wallpaper and login items (message, picture, password field) in **one** window (layer 2004), so Lockie cannot be placed between them. It is either above all of it or below all of it.

### Clock (`Clock/`)
- Seven styles: Standard, Stretch, Serif, Tall, Quiet, Stack and Dial.
- Font styles get glyph outlines from **Core Text** (`CTFontCreatePathForGlyph`) and become a SwiftUI `Shape`. Standard uses SF Pro semibold with proportional digits and slight negative tracking, like the system clock.
- Stretch digits are centre-line `Path`s stroked with round caps (`copy(strokingWithWidth:)`), so line weight stays even at any height. The formulas are in `CLAUDE.md` and covered by tests.
- Glass: the shape is filled with the clock colour at a "frost" opacity over `Color.clear.glassEffect(.clear, in: shape)`. It switches to solid automatically when Reduce Transparency or Increase Contrast is on.
- Colours: Automatic, White, Amber, Coral, Sky, Lilac, Custom, and Wallpaper (Small Player only, tinted from the desktop picture).
- Redraws once a minute with `TimelineView(.everyMinute)`. Glyphs are cached in `ClockGlyphCache`.

### Liquid Glass
- System API only: `glassEffect(_:in:)`, `GlassEffectContainer`, and `glassEffectID` to morph between the two player panels. Never fake glass with blurs or images, and never put glass on glass.
- Player panels use `.clear` glass with a light black tint (`AmbientLayout.panelTint`).

### Weather (`Services/WeatherService.swift`)
- **Open-Meteo** forecast and geocoding APIs. No key is needed, non-commercial use only, and the app must show a visible credit.
- The user types a city and picks a result. No location permission is asked.
- Refreshes at most every 30 minutes and caches to `Caches/.../weather.json`. A cached report is kept for up to 3 hours when offline. After failures it retries after 1, 2, 4… minutes, up to 30.

### Other system features
| Feature | API |
| --- | --- |
| Global shortcut | Carbon `RegisterEventHotKey`, no Accessibility permission. Default ⌃⌥⌘L |
| Battery | IOKit power sources, with a run loop source so it is event driven |
| Open at login | `SMAppService.mainApp` |
| Idle start | `CGEventSource.secondsSinceLastEventType`, sleeping until the threshold could be reached |
| Keep display awake | `ProcessInfo.beginActivity(.idleDisplaySleepDisabled)`, only on mains power |
| Volume | Core Audio, the Mac's main volume and mute, event driven |
| Wallpaper | `WallpaperStore` reads the system's undocumented store; `NSWorkspace.desktopImageURL(for:)` is only the fallback. Decoded off the main thread with ImageIO |

## Performance rules (battery first)

- Under 5% CPU while showing a clock. Near 0% with no wake-ups while hidden.
- Use `TimelineView(.everyMinute)` or `.periodic`. **Never** `.animation(minimumInterval:)`: it ran every frame and cost 26% CPU.
- Timers have tolerance. Sync less often on battery or in Low Power Mode, and skip non-essential animation.
- The only network calls are weather when due, artwork when the track changes, and lyrics when they are on. Each is skipped when the answer is cached.

## Gotchas learned the hard way

- `NSWorkspace.desktopImageURL(for:)` may return the placeholder `DefaultDesktop.heic` when another app set the wallpaper. `WallpaperStore` reads the real picture from the system's wallpaper store; see CLAUDE.md (Depth).
- The zsh `log` builtin shadows the system tool. Use `/usr/bin/log`.
- Ad-hoc builds skip Hardened Runtime even when it is on (Xcode 27.3). Check it on signed builds.
- In Swift Testing, `#expect(f())` where `f` has a default argument can warn under warnings-as-errors. Write `#expect(true == f())`.
- An aspect-fill image inside a `ZStack` can grow the layout past the screen. Draw it in an `.overlay` on a fixed-size view.
- macOS 27.2 moved "Show large clock" off the Lock Screen settings page. Search System Settings for "large clock".
- Screenshots of the lock screen are impossible. To preview the lock screen layout, post a fake `com.apple.screenIsLocked` distributed notification (deliver immediately), then `com.apple.screenIsUnlocked`.

## Status

Version 0.1.0 is released on GitHub, and build order steps 1 to 10 are done. Remaining: a signed and notarised download, which needs a paid Apple Developer account. Featured wallpapers are planned for a later version. See `CLAUDE.md`.
