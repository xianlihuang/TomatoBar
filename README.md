<p align="center">
<img src="TomatoBar/Assets.xcassets/AppIcon.appiconset/icon_128x128%402x.png" width="128" height="128"/>
<p>
 
<h1 align="center">TomatoBar</h1>
<p align="center">
<img src="https://img.shields.io/github/actions/workflow/status/xianlihuang/TomatoBar/main.yml?branch=main"/> <img src="https://img.shields.io/github/downloads/xianlihuang/TomatoBar/total"/> <img src="https://img.shields.io/github/v/release/xianlihuang/TomatoBar?display_name=tag"/>
</p>

<p align="center">
  <img src="screenshot.png" alt="TomatoBar running on macOS 27" width="300"/>
  <br/>
  <sub>TomatoBar on macOS 27 — Liquid Glass, live progress dial, and editable timers.</sub>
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
- Configurable focus, short break, and long break durations — click a number to type it, use the circular −/+ buttons, or scroll slowly in ±1 steps
- Focus sets with a long break after the final interval
- Animated Liquid Glass progress dial and session markers
- Countdown in the menu bar (optional)
- Global start/stop shortcut
- Actionable notifications with a **Skip break** action
- Independent switches, volume controls, and previews for the focus start sound, focus end sound, and focus ambience
- Built-in focus ambience: ticking, rain, waves, and wind (seamless 16-second loops)
- Launch at login
- Sandboxed, with no network access
- JSON event log for productivity analysis
- `tomatobar://` URL scheme for automation

## Install
Download the latest release <a href="https://github.com/xianlihuang/TomatoBar/releases/latest/">here</a>.

Builds are ad-hoc signed and not notarized. If macOS blocks the first launch, right-click
`TomatoBar.app` and choose **Open**.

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
To open or close the popover:
```
open tomatobar://show
open tomatobar://hide
```

## Development
Open `TomatoBar.xcodeproj` in Xcode 27, select the TomatoBar scheme, and run. The app is a
menu bar app (`LSUIElement`), so it does not appear in the Dock.

The app icon source is rendered by `swift Icons/render_icon.swift Icons/TomatoBarLiquidGlass.png`;
`Icons/convert.sh appicon` regenerates the icon set. The built-in rain, waves, and wind loops are
generated deterministically by `swift Tools/generate_ambience.swift TomatoBar/Assets.xcassets`.

## Builds and releases
GitHub Actions builds every push on the `xcode-27` runner and uploads a temporary build
artifact. Ordinary branch pushes do **not** create a release. A release is published only
when a `v*` tag is pushed, or when the workflow is run manually with `release` enabled.
Every versioned release is kept, so older builds remain available. Builds are ad-hoc signed,
not notarized, and the downloadable archive is attached to the release together with its
SHA-256 checksum. All releases are listed at
[github.com/xianlihuang/TomatoBar/releases](https://github.com/xianlihuang/TomatoBar/releases).
See [CHANGELOG.md](CHANGELOG.md) for the main changes in each release.

## Older versions
Touch bar integration is available in TomatoBar versions prior to 3.0. Versions prior to 4.0
support older macOS releases.

## Licenses
 - Windup, ding, and ticking sounds are licensed from buddhabeats
 - Rain, waves, and wind ambience loops are synthesized in-house by `Tools/generate_ambience.swift`
