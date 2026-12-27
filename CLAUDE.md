# Lockie

Lockie is a native, open source Mac app. It puts a Spotify player and a customisable Liquid Glass clock on the lock screen, and shows the same views full-screen on the unlocked Mac.

It is inspired by Canopy and Ambient. Match their quality, but never copy their layouts, assets, names or clock designs.

## How to work

- Build one step from "Build order" at a time. Do not start the next step until I say so.
- Start each step with a short plan: files to add or change, and any risk. Then build it.
- Each step must compile without warnings and end with something I can run.
- End each step with a short list of what I should check by hand. You cannot see the lock screen, so never claim lock screen behaviour works. Ask me to test it and report back.
- Make small, targeted edits. Do not rewrite files that already work.
- If an API behaves differently from what this file says, trust the SDK and Apple's documentation, tell me, and update this file.
- Ask before adding any dependency that is not listed here.
- Tick the step in "Build order" when I confirm it works.

### Git

- Commit only when I ask, once per finished step, with a short imperative message.
- Under the title, say in a sentence or two what changed in the app and why. Never quote my prompts (user's choice, 2026-12-27).
- Commit under my git identity, with Claude as co-author in a `Co-Authored-By` line (user's choice, 2026-12-27, replacing the earlier rule against it).
- No emojis in code, commits, the README or the interface.

## Stack

| Area | Choice |
| --- | --- |
| Platform | macOS 26 or later, Apple silicon only (user's choice, 2026-12-27). No fallbacks for older versions or Intel Macs |
| Language | Swift 6, strict concurrency |
| Interface | SwiftUI, with AppKit for windows |
| Project | XcodeGen (`project.yml`), so the project file is never edited by hand |
| Dependency | [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT), lock screen only |
| Storage | `UserDefaults` for settings, Caches folder for artwork, weather and cut-outs |
| Bundle ID | `io.github.hassanmahmood4.lockie` |

- App Sandbox: off. Hardened Runtime: on.
- Entitlement: `com.apple.security.automation.apple-events`.
- Info.plist: `NSAppleEventsUsageDescription` ("Lockie controls Spotify to show and play your music.") and `LSUIElement` set to true: Lockie lives only in the menu bar (user's choice, 2026-12-23, replacing the earlier Dock app). The icon is always shown, with no switch for it, and there is no Dock icon. Opening the app again shows Settings; launching shows nothing, except Settings the first time. "Quit Lockie" in the menu bar menu really quits. Cmd+Q in a window only closes Lockie's windows, so the lock screen view keeps working; log out, restart and shut down still quit it (the quit event carries a reason). The full-screen view and editor are non-activating panels (`NSPanel` with `.nonactivatingPanel`, `.canJoinAllSpaces` and `.fullScreenAuxiliary`): they take keyboard focus without activating Lockie, so they appear over another app's full-screen Space and macOS never jumps to the Space holding the Settings window. Switching the activation policy to `.accessory` instead was unreliable: the view often opened on another Space.
- Sign development builds with my own development certificate (free Personal Team, set up 2026-12-23, expires 2027-12-23). It is chosen in `Config/Local.xcconfig`, which Git ignores; without that file, `Config/Signing.xcconfig` signs ad hoc. Ad-hoc signing can make macOS ask for the Spotify permission again after each build. Ad-hoc builds also skip Hardened Runtime even when it is turned on (Xcode 27.3), so check it on signed builds.

### Commands

```bash
xcodegen generate
xcodebuild -project Lockie.xcodeproj -scheme Lockie -configuration Debug -derivedDataPath build build
xcodebuild -project Lockie.xcodeproj -scheme Lockie -derivedDataPath build test
open build/Build/Products/Debug/Lockie.app
```

`Tools/make-dmg.sh` builds the release and packages `build/release/Lockie.dmg` (`--app-only` skips the disk image). It signs ad hoc unless `DEVELOPER_ID` is set, never with the development certificate, whose signature shows the owner's email. Release work happens on the `release` branch (user's choice, 2026-12-27).

## Structure

```
project.yml
Lockie/
  App/          LockieApp, AppDelegate, menu bar item, global shortcut
  Services/     SpotifyService, WeatherService, BatteryService, WallpaperService, DepthService, IdleMonitor
  State/        AmbientState, AppSettings
  Views/        AmbientView, CompactPlayer, FullArtworkView, StatusRow
  Clock/        ClockView, ClockStyle, ClockDepth, StretchNumerals, GlyphShape, DialClock
  Editor/       SettingsWindow, ScreenEditor
  Windows/      OverlayWindow, LockScreenHost
LockieTests/
Spikes/LockScreenTest/   separate throwaway target for step 1
```

- `AmbientView` draws everything and knows nothing about windows. `OverlayWindow` and `LockScreenHost` both host it.
- Only `LockScreenHost` may import SkyLightWindow. If it fails, the rest of the app must keep working.
- Services are `@MainActor @Observable` classes behind protocols, so previews and tests use fakes.

## Behaviour

| Situation | What shows |
| --- | --- |
| Spotify is playing | Compact player, or the full artwork view if that was open last |
| Paused, however long | The same player view, dimmed (user's choice, 2026-12-24; it was 2 minutes) |
| Stopped, no song, or Spotify not running | Clock only, with date, weather and battery |
| Weather unavailable | Weather is hidden, with no error on screen |
| No Spotify permission | Clock only, with a prompt in Settings |

- **Start:** menu bar, global shortcut or a chosen idle time. The lock screen view appears when the Mac locks.
- **Exit:** Escape or the shortcut, for the unlocked full-screen view. Moving the mouse does nothing.
- **Sleep:** on mains power, keep the display awake while the unlocked full-screen view is showing. On battery, use normal sleep.
- **Displays:** show the full view on the main display only in version 1.

## Design

It must look like an app Apple would ship with macOS 26.

- Use the system's own Liquid Glass and standard controls. Never imitate glass with blurs, gradients or images.
- Use the system font and SF Symbols only. Exception: the menu bar icon is the Dock icon's record as a one-colour template image (the user rejected a colour version, 2026-12-23), drawn by `Tools/make-icon.swift`.
- The numbers below are for a 1440 x 900 screen. Scale them by `min(width / 1440, height / 900)`.
- If a `design/` folder exists, it holds exported mockup screens. Check them before building any view.

### Compact player

- Glass panel of 340 x 182, corner radius 30, centred horizontally, top edge at 534. (Reduced from 440 x 210, and moved down from 460, at the user's request.) Clear glass with a black tint of 0.2, shared with the full view's controls. Its bottom edge (716) sits just above the system lock screen message, whose text starts near 741; the user's photo on 2026-12-22 placed the message there, with the profile picture from about 780.
- Artwork thumbnail of 62 at the top left, with title, artist and a small waveform beside it. The waveform is a still `waveform` symbol in white (the user's choice, 2026-12-23: animated versions looked unnatural or cost too much CPU).
- Below: elapsed time, progress bar and remaining time. Then previous, play/pause and next, centred, with a loop button at the right (Spotify's `repeating`, on or off).
- The progress bar's played part and the waveform are plain white, like the volume bar (user's choice, 2026-12-24, replacing the cover's colour). Only the loop button, when on, takes the cover's dominant colour (`ArtworkTint.accent`: colourful pixels grouped by hue, the largest group averaged, so the colour is really on the cover; `PlayerTint` keeps its hue and saturation and only lifts dark colours to 0.85 brightness; covers with under about 3% colourful pixels give white). The colour crossfades on track change.
- A volume bar is always shown under the buttons in both players (user's choice, 2026-12-23), in plain white, not the artwork's colour. It shows how loud the music is: the Mac's volume (`VolumeService`, Core Audio, no polling) times Spotify's own `sound volume`, so it moves with the keyboard's volume keys and with Spotify's slider on a phone (2026-12-24). Dragging it sets the Mac's volume and puts Spotify's at 100. It glides to each new level (`.smooth`), only while the volume changes; the song bar does not animate, to save energy. Spotify's own volume alone was tried first and rejected, because the keys did not move the bar.
- Dragging the progress bar seeks. No handle (the user rejected a white dot). The area to grab is larger than the bar. It is an AppKit view that accepts the first mouse press: a SwiftUI gesture loses it in a window without focus, so dragging never worked on the lock screen.
- When the clock is tall, the panel moves down. Its top edge never goes below 550, so it stays above the password field.

### Full artwork view

- Clicking the thumbnail grows it into a large centred square. Clicking the large artwork reverses it.
- The artwork's bottom edge stays at 528. It is about 380 square, and shrinks as the clock grows. It is never smaller than 200.
- Background: the same artwork, filling the screen, softly blurred with richer colour and a vignette (lighter around the big artwork), plus a soft glow of the artwork behind it.
- Controls: glass panel of 340 x 164, corner radius 34, top edge at 552 (bottom 716, just above the system lock screen message), with no thumbnail. Moved up from 624 at the user's request: it covered the password area on the lock screen.
- As in the compact player: a still waveform at the right of the centred title, a loop button at the right of the controls, the progress bar and waveform in white, and the loop button (when on) in the artwork's colour (`PlayerTint`).
- Weather and battery sit beside the date, on one line.
- The user can move the artwork and the player (user's request, 2026-12-24), only in this view, by dragging them in the on-screen editor or with the arrow keys. `BigViewLayout` keeps them on a 20-point grid that runs through the standard places, 20 apart from each other, 12 from the date row and numerals, 40 from the screen's sides and bottom, and 64 from the top. Both may cover the password area (user's choice, 2026-12-24), only when the user drags them there; the standard places stay above it. When the clock grows into one, it moves to the nearest free place and returns when there is room. The places above are the standard ones, and Reset brings them back. While one is moved, faint lines show the middle of the screen, and a yellow line lights up when its edge or middle is in line with the screen's middle or another item (2026-12-25). Within 8 points it snaps into line, even between grid places.
- Lyrics (user's choice, 2026-12-24, moved up from "Not in version 1"): off by default, with a switch, text size, lines (1, 3 or 5), alignment and colour in General. Line by line, not on glass, right of the artwork and level with it, and movable like the artwork and the player. Hidden when a song has no timed lyrics. `LyricsView` uses `TimelineView(.explicit)`, so it wakes only when the line changes. `LyricsLinesView` draws each line once into a layer, and Core Animation slides, scales and fades it (0.55 seconds, at most 60 frames a second, also on battery, but not in Low Power Mode or with Reduce Motion). Animating SwiftUI text stuttered, because it lays the text out again every frame. The current line stays exactly in the middle. Word by word was ruled out for its CPU cost.
- Transition: about 0.55 seconds, one continuous movement of the same artwork using `matchedGeometryEffect`. With Reduce Motion on, crossfade instead.
- A track change crossfades artwork, background and clock tint together.

### Clock

The order from the top is date, time, then weather and battery. Weather shows a symbol, temperature, condition, and high and low. Battery is a small ring with the percentage, hidden on Macs without a battery.

| Style | Look | Source |
| --- | --- | --- |
| Standard (default) | Semibold | System font |
| Stretch | Even lines at any height | Drawn paths, see below |
| Serif | High contrast | System font, serif design |
| Tall | Heavy and condensed | System font, compressed width |
| Quiet | Very thin | System font, ultralight |
| Stack | Hours above minutes | System font, bold |
| Dial | Analog, minimal markers | Drawn |

- The compact player and the full artwork view each store their own style, size, height, thickness, frost and colour.
- Size range: 110 to 300 for the compact view, 100 to 220 for the full artwork view.
- Colour: Automatic, white, amber, coral, sky or lilac. Automatic is white in the compact view and artwork-tinted in the full view.
- Follow the system 12 or 24 hour setting.

**Stretch numerals**

- Draw each digit as a centre line (`Path`), then use `strokedPath` with round caps and joins to get the final shape. This keeps the line weight even at any height.
- Digit width = 0.36 x size. The digit 1 is half that width.
- Height = 0.72 x size x height factor. The factor runs from 1 to 3.
- Line thickness = digit width x (0.13 + 0.0036 x thickness). Thickness runs from 0 to 100.
- Gap between digits = line thickness + 0.26 x digit width.
- Curves are elliptical arcs. The horizontal radius is half the digit width. The vertical radius is the smaller of that and a quarter of the height.
- Clamp the total clock height to 386 in the compact view and 300 in the full artwork view.
- Cover this geometry with unit tests for all ten digits at the smallest and largest settings.

**Clock glass**

- Turn numerals into a `Shape`. Font styles get their glyph outlines from Core Text. Then apply the glass effect to that shape.
- Frost runs from 0 to 100: clear glass at 0, nearly solid at 100. Build it by layering the clock colour over clear glass at rising opacity.
- Solid is the material without glass. Use it automatically when Reduce Transparency or Increase Contrast is on.

### Settings window

- `NavigationSplitView` with Small Player, Big View and General in the sidebar.
- Small Player and Big View show a live preview, a row of clock styles, size, material (Glass or Solid), frost (only with Glass, and not for Dial), colour, and switches for weather and battery. They also have Reset and "Edit on Screen" buttons.
- General: show on the lock screen, display times on battery and on the power adapter, macOS screen saver time, current wallpaper, links to the macOS Lock Screen and Wallpaper settings, open at login, idle start time, shortcut, city, temperature unit, and the Open-Meteo credit.
- Follow the system light or dark appearance.

### On-screen editor

- Opens full-screen over a live copy of the lock screen view, with the password field hidden.
- A white arc handle sits at the clock's bottom right corner. Dragging sideways changes size. With Stretch, dragging up or down changes height on its own. Other styles scale in proportion.
- The clock stays centred, so a sideways drag of 1 point changes its width by 2.
- Arrow keys also resize the clock when the handle is focused.
- Top: close button, Small Player / Big View switch, and Reset.
- Bottom glass bar: style menu, Size, Height, Thickness, material (Glass or Solid), Frost, colours, and weather and battery buttons. Height and Thickness are disabled unless the style is Stretch. Frost is disabled for Dial.
- It edits the same settings as the Settings window, and changes appear in both straight away.

## Technical notes

Items marked "undocumented" are not public API. Isolate each one in a single file and handle failure.

### Spotify

- Control the Spotify desktop app through Apple Events. Do not use the Spotify Web API: it needs Premium and limits new apps to five users.
- Check that `com.spotify.client` is running with `NSRunningApplication` before every script. A `tell application` block would otherwise launch Spotify.
- Read `name`, `artist`, `album`, `artwork url` and `duration` of `current track`, plus `player state`, `player position` and `repeating`. Commands are `playpause`, `next track`, `previous track`, setting `player position` and setting `repeating`. Scripts see repeat only as on or off.
- `duration` is in milliseconds and `player position` in seconds. Confirmed on Spotify 1.3.12 (182,000 for a 3:02 track).
- Listen for the distributed notification `com.spotify.client.PlaybackStateChanged` (undocumented), with the selector-based API and `.deliverImmediately`, like the lock events. It covers new songs, play and pause, but not dragging or volume changes (recorded 2026-12-24, Spotify 1.3.14, from an iPhone). So while playing and visible, a small script reads only the position and `sound volume` every second (2 on battery; about 2 ms of CPU in Lockie and 4 in Spotify), and a jump of over a second starts a full sync. Also resync fully every 5 seconds (10 on battery) while a player view is visible.
- Move the progress bar locally between syncs.
- When Spotify plays on another device, track details may be missing. Show what exists and never crash.
- Keep AppleScript work from blocking animation.
- Do not use `AEDeterminePermissionToAutomateTarget`. On macOS 27.2 it hung forever, even without asking the user, and never reached tccd. Instead, ask for permission by sending one real script when the user chooses "Allow Spotify Access", and remember the answer. Errors -1743 mean access was denied.
- Wrap routine scripts in `with timeout of 5 seconds`, so an unresponsive Spotify cannot block the script queue.

### Lock screen

- macOS has no public way for an app to draw here. SkyLightWindow uses private system APIs that a macOS update can break.
- Its documented call is `SkyLightOperator.shared.delegateView(view, toScreen: screen)`. Its README does not say whether clicks work on the lock screen.
- From its source (1.0.0): `delegateView` takes an `AnyView` and returns an `NSWindowController` that we must keep and close. It makes a full-screen borderless window, calls `makeKeyAndOrderFront`, so the window takes keyboard focus, and moves it into a private space above the lock screen (level 400). `delegateWindow(_:)` does the same for a window we build ourselves.
- Pin SkyLightWindow to exactly 1.0.0. Later commits on `main` add an OpenSwiftUI package dependency in `Package@swift-6.1.swift`.
- Lock and unlock events: distributed notifications `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` (undocumented). Observe them with `addObserver(_:selector:name:object:suspensionBehavior: .deliverImmediately)`. The block-based API leaves them held back while the app is inactive, which a menu bar app always is, so the view never appeared on a real lock.
- Never read or intercept the password field. Never log keystrokes. Keep the area below 780 clear of controls, unless the user moves the Big View's player there. The user chose (2026-12-23) to let the full artwork background cover the login items visually; the window must never take keyboard focus, so typing and Touch ID still reach the password field.
- Big View background (user's choice, 2026-12-23): the artwork blurred across the whole screen, on the lock screen too (it hides the login items; typing and Touch ID still work), made once per song from a 640 px copy (sigma 12, about half the earlier blur, at the user's request), scaled 1.15, saturation 1.35, with a radial vignette (0.18 black at the big artwork, 0.55 at the edges). A soft glow of the artwork (2.4 x its side) sits behind the big artwork. Rejected: a flat 160 px blur with an even dim (muddy), wallpaper with glow only, a box cut-out, a bottom fade and an oval.
- macOS shows its own large clock here. Setup must ask the user to turn it off. On macOS 27.2 "Show large clock" is not on the Lock Screen page; searching System Settings for "large clock" finds it.
- Remove all lock screen windows as soon as the Mac unlocks.
- Lock screen times (user's choice, 2026-12-23): one "Turn on the lock screen" time for battery and adapter (`AutoLock`), then two switches. On battery, `LockScreenTimer` turns the display off after its own time on the lock screen, with `pmset displaysleepnow`, which needs no administrator rights. On the power adapter it holds the display on for as long as the Mac is locked. Connecting or disconnecting the adapter while locked switches between the two. `AutoLock` holds the display on until it locks: otherwise macOS turns the display off first and locks at the same moment, and the view is never seen (tested 2026-12-23). So the screen saver does not start before it. It does not lock while another app keeps the display on (a film or call).
- No screen saver step on the lock screen (user's choice, 2026-12-24: tried and removed). `SACScreenSaverStartNow` (login.framework) does not work on a Mac that is already locked (macOS 27.2): macOS posts `com.apple.screensaver.didstart` and reports it as running, but the aerial draws no frames and the plain lock screen shows. loginwindow's own idle timer also refuses after a direct lock.
- Those options also set the macOS display times (`DisplaySleepSettings`, `pmset -b` and `-c displaysleep`; the adapter becomes 0, Never), so System Settings shows the same. Only an administrator can change them (`IOPMSetPMPreferences` refuses too, checked on macOS 27.2), so macOS shows its own password prompt. If it is cancelled, Settings shows a button to try again and Lockie's own timing still works. Turning an option off puts the original time back, unless it was changed in System Settings since.
- Locking uses `SACLockScreenImmediate` from the private login.framework (undocumented). `ScreenLock` in `AutoLock.swift` is the only code that touches it.
- The macOS screen saver time is `idleTime` in the current-host `com.apple.screensaver` preferences (undocumented). `ScreenSaverSettings` is the only file that touches it.

### Liquid Glass

- Use `glassEffect(_:in:)` with custom shapes, inside a `GlassEffectContainer` when glass elements are near each other. Use `glassEffectID(_:in:)` to morph between the two player panels.
- Never put glass on top of glass.
- macOS draws glass as a flat grey panel in a window without keyboard focus. The lock screen window never has focus, so `LockScreenWindow` overrides the undocumented `_hasActiveAppearance`, which changes only the look (compared side by side on 2026-12-24). Setting `controlActiveState` or overriding `isKeyWindow` does not help. Never give that window focus instead.

### Weather

- Use Open-Meteo's forecast and geocoding APIs. No key is needed.
- The user types a city and picks from the results. Do not ask for location permission.
- Refresh every 30 minutes at most and cache the last result.
- The free tier is for non-commercial use only and requires a visible credit.

### Lyrics

- LRCLIB (`https://lrclib.net/api/get`, then `/api/search` with a length within 3 seconds). No key. It gets the song's name, artist, album and length, and Settings says so and credits it.
- Answers are kept in Caches (500 songs). Songs without lyrics are asked for again after a week.
- Lyrics are copyrighted. The public release keeps this feature, off by default (user's choice, 2026-12-27).

### Other system features

- Battery: IOKit power sources.
- Volume: Core Audio, the virtual main volume and mute of the default output. Outputs without a volume of their own show a dimmed bar.
- Open at login: `SMAppService.mainApp`.
- Idle time: `CGEventSource.secondsSinceLastEventType`.
- Global shortcut: Carbon `RegisterEventHotKey`, which needs no Accessibility permission.
- Keep awake: `ProcessInfo.beginActivity` with `.idleDisplaySleepDisabled`.

### Featured wallpapers

- Eight categories, 3 wallpapers each (user's choice, 2026-12-27): Mountains, Ocean, Space, Cities, Wildlife, Botanical, Anime, Snowboard & Ski.
- Choose every picture with Depth in mind: one clear, centred subject whose top reaches only the lower part of the clock (about 10-30% of its shape), calm space above it, and nothing important behind the player.
- Landscape, ideally 5120 px wide or more. Only pictures we may redistribute in an open source app. Anime means original anime-style art, never characters or frames from existing shows.
- Proposed, not yet confirmed by the user: ship a hand-checked cut-out with each picture, and set the Mac's real wallpaper when one is chosen.

### Depth

- Places the wallpaper's subject in front of the clock.
- Find the wallpaper with `NSWorkspace.desktopImageURL(for:)`, and cut out the subject with Vision's `VNGenerateForegroundInstanceMaskRequest`.
- `desktopImageURL(for:)` can report the placeholder `/System/Library/CoreServices/DefaultDesktop.heic` when another app (such as Ambient) or System Settings set the picture (seen on macOS 27.2). While another app is full screen it also gives that Space's old picture, even to a new process (seen 2026-12-23). So `WallpaperStore` comes first and `desktopImageURL` is only the fallback. It reads the undocumented store `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist` and takes the most recently set picture for the main display (`LastSet`; `LastUse` is unreliable). Apple's aerials show a still from their downloaded video, or a small thumbnail. Other apps' live wallpapers have no file, so the system's answer shows, never an older picture. `WallpaperService` watches that folder (no polling) for as long as the app runs, so the picture follows changes.
- macOS keeps showing a wallpaper after its file is moved or deleted, from a private copy apps cannot read (seen 2026-12-23). `WallpaperCopies` keeps screen-size copies of the last 30 pictures in Caches for this (it was 4, which deleted the only copy of a picture the user went back to, 2026-12-27). System Settings also lets the user choose pictures whose files are already gone. With no copy, and only if the user allowed Screen Recording from Settings > General (their choice, 2026-12-23), `WallpaperCapture` takes one still of the wallpaper's own window with ScreenCaptureKit and saves it as a copy. Never a stream, and never while a full-screen Space shows an older picture. Past the limit, the least recently used copy is deleted. While a capture is pending, the previous picture stays, then crossfades. Otherwise black shows (never the desktop's fill colour alone: the user saw it as a blue flash) and Settings > General explains why.
- Layer order: wallpaper, clock numerals, cut-out subject, then date, weather and battery, which always stay readable. The cut-out is clipped to just around the numerals, as elsewhere it would look the same as the wallpaper. Match the wallpaper's scaling and cropping exactly, or a double edge will show.
- Run it once per wallpaper and display size, off the main thread, and cache the result.
- Compact view and still images only. Disable the button when no subject is found.
- Turn it off automatically when the subject covers more than about 35% of the clock's shape. Tune this by eye. It is measured with the layout's fixed time (10:08), so Depth does not come and go with the minutes. Settings explains why it is hidden.
- On by default, with a switch in Small Player and the on-screen editor. Off with Increase Contrast.
- `DepthService` keeps the last 30 masks in Caches, named after how the picture looks, not its path. An empty file means no subject. Vision took 0.05 to 0.3 seconds on the user's 4 wallpapers (2026-12-27).
- On the lock screen macOS draws the wallpaper, so Depth is off there for aerials, time-of-day pictures and other apps' live wallpapers (`matchesLockScreen`), where a cut-out would not line up.

### Performance

- Battery life comes first. The app must be as light as possible and use as little of the user's battery as it can. When a feature costs noticeable energy, choose the cheaper approach or ask me.
- Under 5% CPU on Apple silicon while showing a clock.
- Near 0% CPU and no wakeups while nothing is visible. Prefer system notifications to polling, and stop every timer, poll and animation when hidden.
- On battery, or with Low Power Mode on (`ProcessInfo.isLowPowerModeEnabled`), sync Spotify less often and skip non-essential animations.
- Allow tolerance on timers so macOS can group wakeups.
- No network requests except weather, only when it is due, lyrics, only when they are on, once per song and not already cached, and album artwork, only when the track changes and it is not already cached.
- Check energy use in Activity Monitor's Energy tab at the end of each step that adds ongoing work.
- No timers or animations while nothing is visible.
- Clock updates once a minute, on the minute.
- For `TimelineView`, use `.everyMinute` or `.periodic`. `.animation(minimumInterval:)` still runs every frame: it cost 26% CPU in the player.
- Nothing may move inside a glass panel. A SwiftUI symbol effect (`variableColor`) on the waveform inside the compact player's glass cost about 45% CPU; Core Animation bars inside it still cost 20-35%. A SwiftUI symbol effect on top of the glass still cost about 40%. The waveform is now still.
- Artwork cache limited to 50 MB.

## Build order

- [x] **1. Lock screen test.** Build `Spikes/LockScreenTest` as a separate small app. I will test each question on my Mac:
  1. Does a window appear on the lock screen?
  2. Does a button there receive clicks?
  3. Can it pause Spotify while the Mac is locked?
  4. Does Liquid Glass pick up the wallpaper behind it?
  5. Can a full-screen image leave the password field visible and usable?
  6. Does the window disappear after unlocking?

  Record the answers in "Lock screen findings". Stop there and wait for me.
- [x] **2. App shell.** Menu bar item, full-screen overlay, global shortcut, Escape to close.
- [x] **3. Spotify service.** Live track, artwork and state as plain text, with working controls and the permission flow.
- [x] **4. Players.** Compact player, then the full artwork view, then the click transition.
- [x] **5. Clock.** Standard style first, then Stretch with tests, then the other five. Add battery and the switch between player and clock.
- [x] **6. Weather.** City search, caching and the offline state.
- [x] **7. Settings window.** All preferences saved between launches, open at login, idle start.
- [x] **8. On-screen editor.** Corner handle and bottom bar.
- [x] **9. Lock screen.** The real `LockScreenHost`, using the findings from step 1, with a switch to turn it off.
- [ ] **10. Depth.** Ship without it if it is unreliable.
- [ ] **10b. Featured wallpapers.** Postponed until after Depth (user's choice, 2026-12-27). See "Featured wallpapers".
- [ ] **11. Release.** README, licence, app icon, signed and notarised download, GitHub release.

## Lock screen findings

Tested on 2026-12-22, macOS 27.2.1, built-in display 1728 x 1117, SkyLightWindow 1.0.0, library window mode (`delegateView`).

1. Window on the lock screen: yes. It appears as soon as `com.apple.screenIsLocked` arrives.
2. Button clicks: yes.
3. Pause Spotify while locked: yes. Apple Events work, about one second per command. Grant the permission while unlocked first.
4. Liquid Glass picks up the wallpaper: yes. Regular glass looked a little too blurred to the user; prefer less blur (`.clear` glass, or low frost) where it fits. `.clear` not yet compared on the lock screen.
5. Full-screen image with the password field visible and usable: yes, reported passed with the box cut-out (460 x 200 at top 680, scaled). Clicks and Spotify also worked with the image showing.
6. Window gone after unlock: yes.

Other notes:
- The `delegateView` window was not key on the lock screen (`isKeyWindow` false), even though it calls `makeKeyAndOrderFront`.
- Unlocking worked with the library window on screen. Keyless mode was not needed and not tested.
- Ad-hoc rebuilds did not lose the Spotify permission during testing.

## Not in version 1

Live wallpapers, custom backgrounds (other than the featured wallpapers), Apple Music and other players, calendar, countdowns, system stats, and different content on each display.

## Ask me when it matters

- What to ship if the lock screen test fails: a full-screen app only, or a different approach. Ask after step 1.
- Licence: MIT, chosen 2026-12-27.
- Downloads: the Lockie and Tray repos stay private until both are complete, then the user makes them public (2026-12-27). The website's download buttons already point at their releases and start to work then. Do not make a separate downloads repo.
- Whether I have a paid Apple Developer account, which notarisation needs. Ask at step 11.
