# Ecoute Synced Lyrics — Design

Date: 2026-12-13
Status: Approved for implementation
Project root: `C:\Users\yuvra\Downloads\Personal Proj\EcouteLyrics`

## Goal

Make tapping the album cover in **Ecoute 1.2.5** on the iPod touch 4 (iOS 6.1.6)
show **time-synced lyrics** for the current track, while preserving Ecoute's
existing cover-flip animation and the song-rating row.

## Context

- Ecoute's cover tap currently flips to a static lyrics overlay over the artwork
  and shows the star rating below. No timing, no highlight, no scroll.
- `BrainzPod/sync.py` already fetches lyrics from LRCLIB but deliberately strips
  LRC timestamps (`strip_lrc_timestamps`) and embeds plain `USLT` / `©lyr`.
- LRCLIB returns `syncedLyrics` (line-level) for most of the library.
- The installed Ecoute binary is FairPlay-encrypted, so the tweak works at
  runtime via MobileSubstrate; the IPA is never modified or re-signed.
- Test fixture: **Reptilia — The Strokes**
  `Library\The Strokes\Room On Fire\02 - Reptilia.mp3`, 218 s,
  iTunes persistent ID 3866, 32 synced lines, current `USLT` is plain text.

## Decision

**Fast route:** embed the LRC text in the standard lyrics tag
(`USLT` for MP3, `©lyr` for M4A). The tweak reads it through the public
`MPMediaItemPropertyLyrics` property. No sidecars, no database path lookup,
no custom tag parser.

Trade-off accepted: players that do not understand LRC (stock Music app) will
show raw `[mm:ss.xx]` timestamps. Ecoute's own overlay is replaced, so the user
does not see them there.

Rejected for v1: ID3 `SYLT`, custom `TXXX`/MP4 freeform atom (needs file-path
resolution + tag parsing), sidecar `.lrc` files (needs a push step).

## Data flow

```
LRCLIB syncedLyrics
  -> mutagen USLT / ©lyr
  -> iTunes sync
  -> MediaLibrary
  -> MPMediaItemPropertyLyrics
  -> tweak LRC parser
  -> CADisplayLink scroll
```

## Components

### 1. BrainzPod script (`BrainzPod/sync.py`)

- `_extract_lrclib_lyrics()` prefers `syncedLyrics` when it contains at least
  two valid timestamps; otherwise falls back to `plainLyrics` / `lyrics.ovh`.
- Do not strip timestamps on the synced path.
- Add a targeted `--refresh-lyrics` action that re-tags one existing file
  without re-downloading the library.
- pytest: synced preserved, plain fallback, malformed LRC, instrumental skip.

### 2. Runtime probe tweak (Milestone 0)

A ~50-line tweak filtered to `com.pixiapps.ecoutemobile` that logs:

- `ECPlayerViewController` method list and ivars
- recursive subview tree (class, frame) after the cover tap
- `artworkView` gesture recognizers and their targets/actions
- first 80 chars of `MPMediaItemPropertyLyrics`

Output to `/tmp/ecoute_probe.log` and `NSLog`. It doubles as the sync
verification test (the lyrics prefix must contain `[00:`).

### 3. Main tweak (`com.pixiapps.ecoutemobile`)

- Swizzle the cover-tap entry point identified by the probe.
- If the current item's lyrics parse to >= 2 timed lines:
  - run the original handler (keeps the flip animation and ratings row)
  - replace Ecoute's lyrics label with `ECSyncedLyricsView` in the artwork area
- Else: call the original handler untouched.
- Fallback if in-place replacement is not clean after the probe: intercept the
  tap entirely, show our overlay over the artwork, and render a read-only
  rating strip below.
- Timer: `CADisplayLink` at 10 Hz reading
  `[MPMusicPlayerController iPodMusicPlayer].currentPlaybackTime`.
  Item-change and playback-state notifications re-parse / pause cleanly.
- On exit, remove the view and restore the original label.

### 4. Parser and view

- `ECLyricsParser`: `[mm:ss.xx]`, `[mm:ss.xxx]`, multiple stamps per line,
  `[offset:+/-ms]`, ignore metadata tags, strip enhanced `<...>` word tags.
  Returns an ordered array of `{time, text}` plus a binary-search index API.
- `ECSyncedLyricsView`: dark translucent panel, ~15 pt Helvetica, current line
  bold white, neighbours dimmed, auto-centred scroll, 3 lines of context.
- No user interaction in v1 (no manual scroll, no translation).

## File layout

```
EcouteLyrics/
  tweak/
    Makefile
    control
    Tweak.xm
    ECProbe.xm
    ECLyricsParser.h / .m
    ECSyncedLyricsView.h / .m
    ECLyricsController.h / .m
    layout/Library/MobileSubstrate/DynamicLibraries/EcouteLyrics.plist
  scripts/
    build.ps1
    deploy.ps1
  docs/superpowers/specs/
```

Build: WSL2 Ubuntu 24.04 + Theos + `iPhoneOS6.1.sdk` (from the
`EachAndOther/Legacy-iOS-SDKs` mirror, since `theos/sdks` now starts at 9.3),
armv7, deployment target 6.0. Packages install to `/Library/MobileSubstrate/...`.

## Test plan

Fixture: Reptilia only, until the full loop works.

1. Library check: `MPMediaItemPropertyLyrics` contains `[00:` after sync.
2. Cover tap shows synced overlay; current line matches audio within ±0.5 s.
3. Seek forward/back: highlight jumps correctly on the next tick.
4. Pause/resume: highlight freezes/resumes.
5. Next track with no LRC: Ecoute's original plain overlay appears.
6. Relaunch Music/Ecoute: no crash, hook still works.
7. A4 sanity: CPU and memory acceptable on iPod touch 4.

Crash logs: `/var/mobile/Library/Logs/CrashReporter/`, `idevicesyslog`.

## Parallel workstreams (swarm)

| Agent | Owns | Depends on |
|---|---|---|
| A | `tweak/` scaffold, Makefile, control, Filter plist, build scripts | nothing |
| B | `ECLyricsParser` + host tests | nothing |
| C | BrainzPod script + pytest | nothing |
| D | `ECProbe.xm` + deploy/read-log script | A |
| E | Review of parser and probe logging | B, D |
| Integrator | `Tweak.xm` hook + view after probe data, merge, build | A–E |

Subagents cannot reach the iPod. Device install/test commands are run by the
user; all agent output must compile without the device.

## Success criteria

- Reptilia: cover tap shows timed lyrics that track playback and seek.
- Tracks without timed lyrics behave exactly as before.
- No crashes on launch, tap, track change, or relaunch.
- The only library change is LRC text inside the existing lyrics tag.

## Out of scope

- Word-by-word highlighting
- `SYLT` / dual-tag / sidecar storage
- On-device lyric fetching
- Lock-screen lyrics
- Any app other than Ecoute 1.2.5
- Modifying or redistributing the Ecoute IPA

## Risks

- The cover tap may be a private gesture action entangled with the flip
  animation; the probe resolves this, otherwise fall back to a full replace.
- iTunes may not refresh the lyrics property for an already-synced track;
  workaround is remove/re-add or a metadata refresh sync.
- A4/256 MB: keep the view text-only, no blur layers.
