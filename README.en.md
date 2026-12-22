<p align="center">
  <img src="docs/icon.png" width="128" alt="Lumen icon">
</p>

<h1 align="center">Lumen</h1>

<p align="center">
  A native YouTube app for macOS: light, ad-free and designed like an Apple app.
</p>

<p align="center">
  macOS 26 · SwiftUI + WebKit · Swift 6.2 · <a href="README.md">Português</a>
</p>

<p align="center">
  <a href="https://github.com/HamiltonPrado/lumen-mac/actions/workflows/build.yml"><img src="https://github.com/HamiltonPrado/lumen-mac/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/HamiltonPrado/lumen-mac/releases/latest"><img src="https://img.shields.io/github/v/release/HamiltonPrado/lumen-mac?label=version" alt="Latest version"></a>
</p>

---

Lumen combines native screens (Home, Subscriptions, Library, search, channels) with a light player that shows only the video, with its own Liquid Glass controls. The full YouTube page only opens when it's really needed, so the app uses much less memory than the site in a browser. The app follows your Mac's language (English, Portuguese, Spanish or French).

<p align="center">
  <img src="docs/video.jpg" width="800" alt="Video screen: player in audio-only mode, with the controls and the time bar preview, and the Up next column">
</p>

<p align="center">
  <img src="docs/pesquisa.jpg" width="395" alt="Search with filters and channels">
  <img src="docs/canal.jpg" width="395" alt="Native channel page">
</p>

<p align="center">
  <img src="docs/perfis.jpg" width="800" alt="Who's watching? screen, with one profile per YouTube account">
</p>

> Lumen is a personal project and is not affiliated with YouTube or Google. It uses your account through the site itself and through internal YouTube interfaces that are not official and may change.

## Features

**Watch**
- TV-style Home: large banner, categories and rows (Continue watching, For you, Subscriptions, Watch later) that you can hide and reorder; varied recommendations that skip what you've already watched
- Light player with native controls: chapters with thumbnails, captions, speed (remembered per channel), quality, loop, sleep timer and a preview when hovering the time bar
- Mini player that keeps playing while you browse, picture in picture and full screen
- Resumes where you left off, including videos watched on other devices; songs start from the beginning
- Audio-only mode (A key) for music and podcasts
- Shorts on their own vertical screen, switching with ↑ ↓

**No distractions**
- Ads blocked everywhere
- Skips sponsors and subscribe reminders with [SponsorBlock](https://sponsor.ajay.app), privately
- "Not interested" and "Don't show this channel" (also tells YouTube)

**Organize**
- Queue: "Play next" and "Add to queue" on any video (⋮ button or right-click); Mixes play in order
- Native playlist pages: play all, shuffle, reorder and remove videos
- Like, Subscribe, Watch later and "Save to playlist…", including creating playlists
- Search with your history's suggestions and filters (type, date, length); search your watch history
- Several YouTube accounts, each with its own session, and a "Who's watching?" screen on launch with your Google account photo

**Community**
- Read and write comments and replies
- Live chat next to the video
- macOS notifications when a channel you subscribe to posts

**Watch on TV**
- AirPlay (Apple TV and AirPlay smart TVs)
- YouTube on TV: finds TVs on the network or links with the TV code, and controls them from the Mac (time, volume, queue), even with another page open; the Mac follows what you do with the TV remote

**Mac**
- Light, dark or automatic theme; keyboard shortcuts (⌘/ lists them all) and arrow-key navigation between videos
- Your videos in Spotlight; optional menu bar control
- In Low Power Mode: 720p at most, lighter images and less animation
- Tells you when there's a new version and updates with one click

## Install

**Easiest:** download `Lumen-<version>.dmg` from [Releases](https://github.com/HamiltonPrado/lumen-mac/releases/latest), open it and drag Lumen to Applications. The app isn't signed by a registered Apple developer, so macOS blocks it the first time: go to **System Settings → Privacy & Security** and click **Open Anyway**. Later versions install from inside the app.

**With Homebrew:**

```bash
brew install --cask hamiltonprado/lumen/lumen
```

Runs on Apple Silicon and Intel Macs (macOS 26 or later).

**From source:** requires macOS 26 and Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/HamiltonPrado/lumen-mac.git
```

```bash
cd lumen-mac && ./build-app.sh
```

The app is in `build.noindex/Lumen.app`. Sign in to YouTube inside the app the first time.

## Development

| Command | What it does |
|---|---|
| `./build-app.sh` | Builds the normal app, without test code |
| `./build-app.sh --tests` | Builds `LumenTests.app`, with the automated tests (`TL_TEST_*`) |
| `./build-app.sh --dmg` | Also builds the `.dmg` installer for Releases |

Code layout, conventions and the list of tests are in [ARCHITECTURE.md](ARCHITECTURE.md) (Portuguese). Translations are in `Localization/en.lproj/Localizable.strings` (the key is the Portuguese text).

## Privacy

- Your YouTube session stays in the app, like in a browser. Lumen has no servers of its own.
- SponsorBlock only receives the first 4 characters of a video code, so it doesn't know what you're watching.
- What you watch, used for search suggestions and "Continue watching", stays on this Mac only.

## License

[MIT](LICENSE).
