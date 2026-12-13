# Ecoute Lyrics

Time-synced lyrics for **Ecoute 1.2.5** on a jailbroken **iPod touch 4 / iOS 6**.

Ecoute already loads embedded LRC text into its own lyrics `UITextView`. This
tweak reads that text, hides the static view, and draws a scrolling, highlighted
lyrics panel on top of the artwork — driven by the music player clock.

`MPMediaItemPropertyLyrics` is not reliable on iOS 6 (it returns nil even when
the file contains `USLT`), so the tweak deliberately uses Ecoute's own lyrics
text view as the source.

## Features

- Auto-centring synced lyrics with the current line highlighted
- **Tap a line** to seek to that timestamp
- **Tap an empty area** to hide the lyrics
- **Drag** to scroll manually; auto-centring resumes after a pause
- **Long-press** for the settings sheet
  - font size 14–26 (default 22)
  - panel background opacity
  - auto-scroll pause (2–10 s)
  - per-track sync offset (−5…+5 s, 0.5 s steps) with persistence
- Falls back to Ecoute's plain lyrics when a track has no timestamps

## Requirements

- Jailbroken iPod touch 4 (or other armv7 iOS 6 device)
- Ecoute 1.2.5 installed (the app is **not** included)
- Lyrics embedded as LRC in `USLT` (MP3) or `©lyr` (M4A)
- For building: WSL2 Ubuntu + Theos + `iPhoneOS6.1.sdk`

LRC tagging can be done with any tagger. The companion
[BrainzPod](https://github.com/yuvraj-dw/Brainzpod) pipeline fetches synced
lyrics from LRCLIB and writes `USLT`/`©lyr` automatically.

## Build

The build scripts are Windows PowerShell wrappers around a WSL2 + Theos
toolchain.

1. Install WSL2 Ubuntu 24.04, Theos (`/home/dev/theos`) and `iPhoneOS6.1.sdk`
   (for example from the `EachAndOther/Legacy-iOS-SDKs` mirror).
2. From Windows:

   ```powershell
   .\scripts\build.ps1
   ```

   The script syncs the project into WSL, runs `make package`, and copies the
   `.deb` back to `packages\`.

   Build the diagnostic probe instead with:

   ```powershell
   .\scripts\build.ps1 -Probe
   ```

3. Install on the device with iFile/Filza (tap the `.deb` → Install) or:

   ```powershell
   .\scripts\deploy.ps1 -DeviceHost <ssh-host>
   ```

Theos target: `iphone:clang:6.1:6.0`, `ARCHS = armv7`. The tweak is filtered to
`com.pixiapps.ecoutemobile`.

## Usage

1. Play a track in Ecoute and tap the cover.
2. If the track has timed lyrics, the static lyrics view is replaced by the
   synced panel.
3. Tap a line to seek; tap a gap/margin to hide; drag to scroll; long-press for
   settings.
4. If a track's lyrics run ahead or behind the song, open settings and adjust
   the per-track offset:
   - lyrics **behind** the song → **+0.5 s**
   - lyrics **ahead** of the song → **−0.5 s**

Offsets are stored per track (persistent ID, with artist/title fallback).

## Repository layout

```
tweak/
  Tweak.xm                  hooks into ECPlayerViewController
  ECLyricsParser.*          LRC parser (timestamps, offsets, enhanced tags)
  ECSyncedLyricsView.*      scrolling panel, tap/scroll/long-press
  ECLyricsController.*      playback clock, display link, offsets, settings
  ECSettingsViewController.* settings sheet
  ECProbe.xm                diagnostic probe (PROBE=1 only)
  Makefile, control, EcouteLyrics.plist
scripts/
  build.ps1                 WSL2 + Theos build
  deploy.ps1                SSH install
tests/
  parser_tests.m            LRC parser host tests
docs/
  superpowers/specs/        design spec
```

## Notes

- The panel is portrait-first for the 3.5" screen.
- Per-track offsets are stored in `NSUserDefaults` inside Ecoute's process.
- Seek/timing uses `MPMusicPlayerController.currentPlaybackTime`.
- The `[offset:±ms]` LRC tag is honored by the parser; an in-app offset stacks
  on top of it.

## Disclaimer

Personal-use tweak. No app binary, IPA or DRM material is included or
distributed. Not affiliated with PixiApps or Apple. Modifying a paid app may
violate its terms of service; use at your own risk.
