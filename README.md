<p align="center">
<img src="TomatoBar/Assets.xcassets/AppIcon.appiconset/icon_128x128%402x.png" width="128" height="128"/>
<p>
 
<h1 align="center">TomatoBar</h1>
<p align="center">
<img src="https://img.shields.io/github/actions/workflow/status/xianlihuang/TomatoBar/main.yml?branch=main"/> <img src="https://img.shields.io/github/downloads/xianlihuang/TomatoBar/total"/> <img src="https://img.shields.io/github/v/release/xianlihuang/TomatoBar?display_name=tag"/>
</p>

<p align="center">
  <img src="screenshot.png" alt="TomatoBar 4.1 running on macOS 27" width="300"/>
  <br/>
  <sub>TomatoBar 4.1 on macOS 27 — focus dial, ambience, local statistics, and editable timers.</sub>
</p>

## Overview
TomatoBar is a focused Pomodoro timer that lives in your macOS menu bar. It keeps the
technique simple: choose a focus interval, work until the timer ends, take a short break,
and take a longer break after a full set.

Version 4 is rebuilt for **macOS 27** and adopts the **Liquid Glass** design language. The
popover now has a live progress dial, session markers, glass controls, and a cleaner
settings layout, while the timer engine is more reliable across sleep, wake, and repeated
intervals.

## Requirements
- macOS 27 or later
- Apple silicon Mac

## Features
- Lock-screen style countdown numerals inside a live Liquid Glass progress dial; the elapsed portion grows clockwise from 12 o'clock, with round −5 / +5 minute buttons perched like ears on the dial
- Configurable focus, short break, and long break durations — click a number to type it, use the circular −/+ buttons, or scroll slowly in ±1 steps
- Rhythm presets (25/5, 50/10, 45/15) and a custom preset, plus an optional goal for the current focus session
- Pause / resume, extend or shorten by 5 minutes, and skip a break
- Focus sets with a long break after the final interval, plus session markers
- Local statistics (today, this week, streak, recent sessions) derived from the JSON event log
- Countdown in the menu bar (optional) and a right-click quick menu on the menu bar icon
- Global shortcuts for start/stop, pause/resume, skip break, extend and shorten
- Apple Shortcuts / App Intents support alongside the `tomatobar://` URL scheme
- Actionable notifications with a **Skip break** action
- Independent switches and previews for the focus start sound, focus end sound, and focus ambience, with fade in/out
- Built-in focus ambience: ticking, light rain on banana leaves, waves, walking through fallen leaves, babbling stream, forest birds, campfire, and thunderstorm (seamless loops)
- Menu bar glyph reflects the timer state: plain tomato when idle, W while focusing, R/L on breaks, and pause bars inside the plain tomato while paused
- First-run guide, reset-to-defaults, VoiceOver labels and adjustable controls
- Launch at login
- Sandboxed, with no network access
- JSON event log for productivity analysis

## Install

### Download
Download the latest release <a href="https://github.com/xianlihuang/TomatoBar/releases/latest/">here</a>.

Builds are ad-hoc signed and not notarized. If macOS blocks the first launch, right-click
`TomatoBar.app` and choose **Open**, or allow it under **System Settings → Privacy & Security**.

### Homebrew (tap this repository)
This repository is also a Homebrew tap (see `Casks/tomatobar.rb`). Tap it explicitly and
install the cask from this fork:

```sh
brew tap xianlihuang/tomatobar https://github.com/xianlihuang/TomatoBar
brew trust xianlihuang/tomatobar   # Homebrew 7+ requires trusting third-party taps
brew install --cask xianlihuang/tomatobar/tomatobar
```

Use the fully qualified cask name so Homebrew picks this fork's release instead of the
upstream `tomatobar` cask. To upgrade later:

```sh
brew update
brew upgrade --cask xianlihuang/tomatobar/tomatobar
```

The release is ad-hoc signed and not notarized. If macOS blocks the first launch,
right-click `TomatoBar` in `/Applications` and choose **Open**, or allow it under
**System Settings → Privacy & Security**. Homebrew no longer officially supports
bypassing Gatekeeper with `--no-quarantine`; the tap itself does not change that.

## Integration with other tools
### Event log
TomatoBar logs state transitions in JSON format to
`~/Library/Containers/com.github.ivoronin.TomatoBar/Data/Library/Caches/TomatoBar.log`.
The log is checked at launch and rotated when it exceeds 5 MB (one `.1` backup is kept).
Use this data to analyze your productivity and enrich other data sources.

### Starting and stopping the timer
TomatoBar can be controlled using `tomatobar://` URLs. To start or stop the timer from the
command line:
```
open tomatobar://startStop
```
To skip a break:
```
open tomatobar://skipRest
```
To pause, resume, extend or shorten by 5 minutes, or query the current state:
```
open tomatobar://pause
open tomatobar://resume
open tomatobar://pauseResume
open tomatobar://extend
open tomatobar://shorten
open tomatobar://status   # copies a JSON status payload to the clipboard
```
To open or close the popover:
```
open tomatobar://show
open tomatobar://hide
```

The same actions are exposed as App Intents for Apple Shortcuts (Start/Stop, Pause/Resume,
Skip Break, Extend/Shorten 5 Minutes, Timer Status).

## Development
Open `TomatoBar.xcodeproj` in Xcode 27, select the TomatoBar scheme, and run. The app is a
menu bar app (`LSUIElement`), so it does not appear in the Dock.

The app icon source is rendered by `swift Icons/render_icon.swift Icons/TomatoBarLiquidGlass.png`;
`Icons/convert.sh appicon` regenerates the icon set. The built-in ambience loops
(`rain`, `waves`, `wind`, `stream`, `forest`, `fire`, `storm`) are seamless AAC loops cut from CC0
field recordings; `Tools/generate_ambience.swift` is the legacy synthesizer used before
4.1.0 and is no longer needed to build the app.

## Builds and releases
GitHub Actions builds every push on the `xcode-27` runner and uploads a temporary build
artifact. Ordinary branch pushes do **not** create a release. A release is published only
when a `v*` tag is pushed, or when the workflow is run manually with `release` enabled.
Every versioned release is kept, so older builds remain available, and each release body
lists only the changes since the previous release. Builds are ad-hoc signed, not notarized,
and the downloadable archive is attached to the release together with its SHA-256 checksum.
All releases are listed at
[github.com/xianlihuang/TomatoBar/releases](https://github.com/xianlihuang/TomatoBar/releases).
See [CHANGELOG.md](CHANGELOG.md) for the main changes in each release.

Run `Scripts/install-hooks.sh` once per clone to install the `pre-push` hook. Every push
then builds an ad-hoc signed local app at `.build/local/TomatoBar.app` (plus a zip archive)
so the exact commit can be inspected and tested before or after pushing. Set
`SKIP_LOCAL_BUILD=1` to skip the build for a single push.

## Older versions
Touch bar integration is available in TomatoBar versions prior to 3.0. Versions prior to 4.0
support older macOS releases.

## License
TomatoBar is distributed under the [MIT License](LICENSE), the same license as the original
TomatoBar project. The original copyright notice is preserved in `LICENSE`.

Third-party assets:
 - Windup, ding, and ticking sounds are licensed from buddhabeats
 - Rain, waves, leaves, stream, forest, campfire, and thunderstorm ambience loops are derived
   from CC0 recordings published on Freesound (`felix.blume`'s "Light rain in a field of
   bananas trees", `SamsterBirdies`' "Calm ocean waves", `bassimat`'s "Walking on Dry Leaves
   in Puglia", `hoshisato`'s babbling brook, `jalbrecht_d`'s "birds_morning_08062013",
   `kyles` for campfire, and `papedo`'s "Thunder Rain long"), trimmed, loudness-normalized,
   and cross-faded into seamless loops
 - The legacy in-house synthesizer `Tools/generate_ambience.swift` remains in the repo
   under the project's MIT license
