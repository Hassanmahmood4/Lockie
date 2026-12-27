<p align="center">
  <img src="Lockie/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" alt="Lockie app icon">
</p>

<h1 align="center">Lockie</h1>

<p align="center">A Spotify player and a Liquid Glass clock for your Mac's lock screen.</p>

Lockie is a native Mac app that lives in the menu bar. When you lock your Mac, it shows what is playing on Spotify, a clock you can shape to your taste, the weather and your battery. The same view can also fill the screen while the Mac is unlocked.

![The Small Player over a wallpaper of a lighthouse, which stands in front of the clock](docs/images/small-player.jpg)

Lockie is an early version. The pictures here show the real app with a demo wallpaper, song and lyrics.

## Download

1. Download `Lockie.dmg` from the [latest release](https://github.com/Hassanmahmood4/Lockie/releases/latest) and open it.
2. Drag Lockie into Applications.

   <img src="docs/images/install.png" width="560" alt="The install window: an arrow points from Lockie to the Applications folder, above a large record">

3. Eject the Lockie disk in Finder and open Lockie from Applications.

### "Lockie" Not Opened

Lockie is not notarised by Apple yet, so macOS blocks it the first time and shows this message:

<img src="docs/images/not-opened.png" width="280" alt="macOS message: Lockie Not Opened. Apple could not verify Lockie is free of malware that may harm your Mac or compromise your privacy. Buttons: Move to Trash, Done.">

To open it:

1. Click **Done**, not Move to Trash.
2. Open **System Settings** > **Privacy & Security**.
3. Scroll down to the message about Lockie and click **Open Anyway**.
4. Confirm with your password or Touch ID.

You only do this once for each version. Then follow the [first steps](#first-steps).

## Features

- **Two player views.** A small glass player, or a Big View with large artwork over a blurred background. Click the artwork to move between them.
- **Full control from the lock screen.** Play, pause, skip, seek, loop and change the volume.
- **Seven clock styles.** Standard, Stretch, Serif, Tall, Quiet, Stack and Dial, in glass or solid, with your own size and colour.
- **Depth.** The subject of your wallpaper can sit in front of the clock.
- **Synced lyrics.** Optional, line by line, in the Big View.
- **On-screen editor.** Resize the clock by dragging its corner, and place the artwork, player and lyrics on a grid.
- **Weather and battery.** Pick a city by name. Lockie never asks for your location.
- **Display times.** Choose when the Mac locks, and how long the display stays on.
- **Light on energy.** Nothing is animated or refreshed while Lockie is hidden.

![The Big View with large artwork and synced lyrics](docs/images/big-view.jpg)

<p align="center">
  <img src="docs/images/settings.png" width="600" alt="Lockie's settings, with a live preview and seven clock styles">
</p>

## Requirements

- A Mac with Apple silicon (M1 or later). Intel Macs are not supported.
- macOS 26 or later
- The Spotify desktop app. A Premium account is not needed.
- To build: Xcode with the macOS 26 SDK or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build

```bash
brew install xcodegen
git clone https://github.com/Hassanmahmood4/Lockie.git
cd Lockie
xcodegen generate
xcodebuild -project Lockie.xcodeproj -scheme Lockie -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/Lockie.app
```

Builds are signed ad hoc by default, so macOS may ask for permissions again after each build. To use your own certificate, create `Config/Local.xcconfig`. Git ignores this file.

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = <your team ID>
```

Run the tests with:

```bash
xcodebuild -project Lockie.xcodeproj -scheme Lockie -derivedDataPath build test
```

## First steps

1. Open Spotify, then choose **Allow Spotify Access** from Lockie's menu bar icon.
2. Turn off the Mac's own large clock, so the two do not overlap. Search System Settings for "large clock" and set **Show large clock** to **Never**.
3. Choose your clock in **Settings**, or use **Edit on Screen**.
4. Lock your Mac with Control-Command-Q.

To open the full-screen view while unlocked, press Control-Option-Command-L. Press Escape to close it. You can change the shortcut in Settings.

## Good to know

- **The lock screen uses private system features.** macOS has no public way for an app to draw there. Lockie uses [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow), and a macOS update could break this part. The full-screen view does not depend on it.
- **Your password stays private.** Lockie never reads the password field or records what you type.
- **Main display only.** Other displays do not show Lockie yet.
- **Depth depends on the wallpaper.** It needs a clear subject, and it hides when the subject would cover too much of the clock.

## Privacy

Lockie has no account, no analytics and no server of its own. It connects to the internet only for:

| What | Service | What is sent |
| --- | --- | --- |
| Weather | [Open-Meteo](https://open-meteo.com) | The city you search for and its coordinates |
| Album artwork | Spotify's image server | The artwork's address |
| Lyrics, only if turned on | [LRCLIB](https://lrclib.net) | The song's name, artist, album and length |

The wallpaper's subject is found on your Mac, and the picture never leaves it. Screen Recording permission is optional. Lockie uses it only to take a still picture of a wallpaper whose file is missing.

## How it is built

Swift 6 and SwiftUI, with AppKit for the windows. [TECH_STACK.md](TECH_STACK.md) explains the structure and the main technical choices.

## Credits

- Weather data by [Open-Meteo](https://open-meteo.com)
- Lyrics by [LRCLIB](https://lrclib.net)
- Lock screen window by [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow), [MIT licence](Lockie/ThirdPartyNotices.txt)
- Inspired by Canopy and Ambient

Lockie is not affiliated with Spotify or Apple.

## Licence

Lockie is free to use, but it is not open source. You may read the code here, but not change it or share your own version. See [LICENSE](LICENSE).
