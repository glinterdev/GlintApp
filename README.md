# Glint

A free macOS app that turns your own GIFs, videos and YouTube links into a live desktop wallpaper — with one wallpaper per display, per-display frame rate and resolution, and a Liquid Glass UI. (Sponsorship placements were built in and are switched off for now; see *Where the ads and sponsorships go*.)

No screen recording permission is needed. Glint never captures your screen: it plays your own files in a window that sits behind everything else.

## Build and run

1. Open `Glint.xcodeproj` in Xcode.
2. Pick the **My Mac** destination and press **Run**.
3. Signing is set to *Sign to Run Locally*, so no Apple developer account is needed.

Requires macOS 15 or later and Xcode 16 or later. Liquid Glass UI (`.glassEffect`, `.buttonStyle(.glass)`) is used on macOS 26+, with a material fallback on older versions.

## What it does

- **Your own wallpapers.** Drag in a GIF, MP4, MOV or M4V. GIFs are decoded once and re-encoded into an H.264 loop at import, so they play through the hardware decoder instead of costing CPU on every frame.
- **One wallpaper per display.** Every connected screen gets its own assignment, its own frame rate, resolution, fit mode and dim level. "Follow all displays" is the default, and any display can be given something different.
- **Frame rate and resolution control.** Per display, or as an app-wide default, with presets for *Match source*, *Efficient* (1080p / 30), *Balanced* (1440p / 60) and *Cinematic* (1080p / 24).
- **YouTube links.** Paste a link and Glint downloads it with `yt-dlp`, then treats it like any other file. See below.
- **Never paused, never any controls.** Wallpaper windows are borderless, sit at the desktop window level, and `ignoresMouseEvents` is on, so there is nothing to click, no player controls, and no hover UI. Playback is a plain `AVSampleBufferDisplayLayer` fed by the app — no `AVPlayerView`, and no `AVPlayer` unless a file cannot be read at all (see *When the desktop stops moving*).
- **Liquid Glass everywhere.** The sidebar, cards, chips and buttons use `glassEffect` / `glassTint` / `.buttonStyle(.glass)` on macOS 26+, each with a material fallback.
- **One icon everywhere.** The app icon is the same mark as the sidebar tile — the `sparkles.tv` screen on an indigo gradient — and it is the bundle's own icon, never swapped at runtime, so Finder, the closed Dock and the running app all show the same picture.
- **Smooth motion.** Spring page transitions, a matched-geometry sidebar pill, hover lift on cards, and animated panels.

## One instance only

Two copies of Glint running at once is itself a fault: each puts its own borderless window at the desktop level for every display, so one sits on top of the other, both decode the same file, and the compositor stops handing frames to the covered one — which looks exactly like the wallpaper freezing (its own log shows `rate=1.00, playing` while the picture does not move). A second copy takes a file lock in `~/Library/Application Support/Glint/instance.lock`, finds it held, brings the running Glint to the front and quits. The lock is held by the kernel for as long as the process lives, so a crashed or force-quit copy never blocks the next launch.

## When the desktop stops moving

Wallpapers pause for real reasons, so Glint says which one: display sleep, screen lock, Low Power Mode or battery. A banner at the top of every page names the reason and offers **Resume**, and the sidebar's *Desktop playing* switch is pinned to the bottom so it is always reachable. Pausing in Low Power Mode is off by default — a wallpaper that quietly stops looks broken.

A pause lasts for the session only. The switch is not saved, so relaunching Glint always brings the desktop back to life.

**A frozen picture.** Playback does not go through `AVPlayer` unless it has to. An `AVPlayer` drives its clock from the renderer's display link, so when that link stops being serviced the player's clock stops while it still reports `rate = 1`, `state = playing` — the desktop freezes on a stale frame and nothing in the app can tell why. That is exactly what the log showed on this Mac, on both displays at the same second.

So Glint reads the file itself and hands the frames to the display layer: `FrameFeeder` reads the movie with `AVAssetReader` and enqueues each sample into `AVSampleBufferDisplayLayer`. There is no player clock left to stall. The renderer's own clock is the master instead: the feeder keeps a fifth of a second of frames queued ahead of it and lets the renderer time the display, so a layer that stops accepting frames only slows the feed down and picks up again by itself as soon as it accepts. Long gaps are honoured rather than skipped — a screen recording that holds a still shot for eight seconds is content, and the layer keeps that frame up for exactly that long.

**Looping.** The end of the file is a rewind, not a player to re-arm. Each pass is re-timed onto one continuous media clock — pass two's frames start where pass one's ended — so the renderer sees a single unbroken stream of timestamps and is never flushed, rewound or re-primed. That is deliberate: flushing an `AVSampleBufferDisplayLayer` tears down its decoder, and the frames after a flush have to start one from scratch, which shows up as a pause at the end of every loop. The feeder stays a fifth of a second ahead of the renderer's clock, so the renderer always has the next few frames in hand and does the fine timing itself.

A pass lasts as long as the *video* does, measured from its own samples, not as long as the file's header claims. That distinction is not academic: a downloaded "live wallpaper" stream can declare twice the length of the video it holds, with one frame stamped at that fake end. Playing that timeline literally holds the last picture for the missing seconds on every loop — a pause with no visible cause. Glint notices the marker and loops over the video itself, and says so in the log. Measured here: one wallpaper of this kind now loops every 7.28 s (its video's real length) instead of 14.56 s, with the longest gap between frames 60 ms.

**If a file cannot be read.** A compressed pass-through reader is tried first, then a reader driven through the video composition, then one that decodes. If all three refuse the file, the surface falls back to `AVQueuePlayer` + `AVPlayerLooper` on the layer underneath, because a black desktop is worse than a plain player. A reader that fails part-way is not rewound into the same failure: that reading is retired and the next one is tried.

The watchdog checks every second that frames are actually being handed over — a count of frames presented, which cannot report healthy while showing nothing. It also watches the renderer's own clock: a clock that has run more than a second past the last frame the feed handed over means the layer is not taking what it is given, which is a frozen picture the frame count alone would miss. Two such checks rebuild the feed; three rebuilds in a minute hand the display to the player engine. A feed that is deliberately holding a frame is not a stall, so variable-frame-rate content does not trip it.

**App Nap.** An app macOS does not consider "active" is otherwise throttled in the background, and a throttled app is a frozen picture that still reports `playing`. Glint holds a `ProcessInfo` activity of type `.userInitiated` while wallpapers are playing, which is the type that actually disables App Nap: on this Mac `.userInitiatedAllowingIdleSystemSleep` registers no system assertion at all (it appears nowhere in `pmset -g assertions`), while `.userInitiated` shows up as `PreventUserIdleSystemSleep`. The activity is released whenever the wallpapers are paused, including when the display sleeps, so the Mac still sleeps when nobody is looking at it.

**What the log shows.** Each intervention is written to `~/Library/Application Support/Glint/logs/playback.log`, and written synchronously — a line from a feed that is torn down a moment later is never lost in a queue. It records which reading the file needed, how many passes the feed has made, why a feed gave up, and, for a stall, the wallpaper window's `occlusionState`, `isVisible` and `isOnActiveSpace`. A line like `picture stalled (behind=2.4s passes=3 frames=1500 occluded=8194 visible=true)` means the window was neither covered nor on another Space: the system was not withdrawing it, and the Mac had not slept or locked. Each loop also writes one line, at most every thirty seconds, with what the join cost — `loop join at 7.3s, reader restarted in 2 ms` is a loop nobody will notice.

## Efficiency model

The app is built around not doing work:

| Behaviour | Where |
| --- | --- |
| One player per display that actually has a wallpaper | `WallpaperController.sync` |
| Players torn down when a display loses its assignment | `DisplaySurface.close` |
| Only one Glint runs at a time, so no wallpaper window is ever covered by another's | `AppDelegate.claimSingleInstance` |
| Playback without an `AVPlayer`: frames read from the file and enqueued into the display layer | `FrameFeeder.pump`, `AVSampleBufferDisplayLayer` |
| A file the reader cannot read still puts a picture up | `DisplaySurface.startPlayer` |
| A frozen picture caught by counting frames actually presented, and by the renderer's clock outrunning the feed | `FrameFeeder.framesShown`, `FrameFeeder.behindClock` |
| Passthrough playback by default (no video composition at all) | `PlaybackSettings.isPassthrough` |
| Resolution/frame-rate caps applied once at import, or by a composition only when asked for | `VideoTranscoder`, `DisplaySurface.composition` |
| GIF → H.264 conversion once, at import | `GIFTranscoder` |
| Pause on display sleep, system sleep and screen lock | `PowerMonitor` |
| Optional pause in Low Power Mode | `PowerMonitor.shouldPause` |
| Optional pause while on battery (`pmset -g batt`, polled once a minute) | `PowerMonitor` |
| Optional pause when the desktop is covered (`NSWindow.occlusionState`) | `WallpaperController.isHidden` |
| Window shadows, animations and mouse events all off | `WallpaperWindow` |

The "pause when the desktop is covered" switch is off by default: some window managers report the desktop as hidden, and a desktop that quietly goes black is worse than one that keeps decoding. Turn it on if it behaves on your machine.

## YouTube links and `yt-dlp`

Fetching a YouTube link needs `yt-dlp`, which an app cannot ship by itself. So Glint asks:

- **At launch**, if `yt-dlp` is missing, Glint offers to install it — no link to hunt down, no command to type.
- **In that prompt**, *Install yt-dlp* runs `brew install yt-dlp` in your own account and shows every line Homebrew prints. Nothing runs until you press the button, and the install can be stopped.
- **"Don't ask again"** stops the launch prompt. *Settings → YouTube support* shows whether the tool is there, starts the install again, and turns the launch prompt back on.
- **Without Homebrew**, the prompt offers brew.sh and the official `yt-dlp` release page instead, and the Add window still lets you copy the command.

The command it runs, if you would rather do it yourself:

```sh
brew install yt-dlp
```

Glint looks for `yt-dlp` in `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, `/opt/local/bin` and your `PATH`.

**Resolution.** The *Cap resolution* setting in Settings → Importing is the download resolution too: 720p, 1080p, 1440p or 4K selects that stream. Because a wallpaper is muted, Glint downloads a video-only stream and never needs to merge audio, so no `ffmpeg` is required and any resolution YouTube offers is reachable. Up to 1080p it asks for H.264; 1440p and 4K use YouTube's AV1 streams in mp4, which macOS decodes. YouTube's WebM/VP9 streams are deliberately skipped — macOS opens the mp4 container but has no VP9 decoder, and YouTube only ships VP9 inside WebM. Local files are not affected by any of this: a 4K MP4 you drag in plays at 4K.

The install runs through your login shell with a cleaned environment (Xcode's `DYLD_*` variables are removed, which otherwise break Homebrew's bundled Ruby), lets Homebrew refresh its own data, and retries once after `brew update` if the first attempt fails. Every run writes its full output to `~/Library/Application Support/Glint/logs/yt-dlp-install.log`, and a failure shows the actual error line with **Copy log** and **Show log** buttons.

When Glint runs `yt-dlp`, it hands it a `PATH` that includes Homebrew's bin directory. YouTube's player challenge needs a JavaScript runtime (`deno`, which Homebrew installs alongside yt-dlp), and a GUI app's default `PATH` does not include Homebrew — without this the fetch fails with "Requested format is not available". If that runtime is genuinely missing, Glint says so and suggests `brew install deno`.

Only download videos you have the rights to use. Glint is not affiliated with YouTube.

## Where the ads and sponsorships go

**The placements are switched off at the moment.** No page draws a card, the menu bar has no sponsor line, and Settings only manages the file. Nothing was deleted: `SponsorSlotView`, `sponsors.json`, `SponsorService`, the `Slot` list and the `showSponsors` setting are all still here, so putting a `SponsorSlotView(slot:)` back into the page that used it brings the placements back.

Every placement is a `SponsorSlotView` driven by `sponsors.json`. Slots are:

| Slot | Where it appears when placements are on |
| --- | --- |
| `sidebar` | The card under the sidebar navigation, always on screen |
| `homeHero` | The wide banner under the live preview on *Now showing* |
| `libraryInline` | A tile between wallpapers in the library grid |
| `settings` | The card at the bottom of *Displays* and *Settings* |
| `menuBar` | One line in the menu bar menu |

To plug in real campaigns, either edit `Glint/Resources/sponsors.json` before building, or press **Create sponsors.json** in Settings — Glint writes an editable copy to `~/Library/Application Support/Glint/sponsors.json` and prefers it over the bundled file on the next launch.

A card looks like this:

```json
{
  "id": "sidebar-house",
  "slot": "sidebar",
  "headline": "Your product here",
  "body": "The sidebar card is visible the whole time Glint is open.",
  "cta": "Sponsor Glint",
  "url": "https://example.com/sponsor",
  "tintHex": "5C6BFF",
  "isPlaceholder": true
}
```

`isPlaceholder: true` draws the card in the muted "your ad here" style, with a dashed border. Set it to `false` for a real campaign: it then uses the sponsor's tint, solid border and a clickable call to action that opens `url`. Multiple cards in one slot rotate every nine seconds with a fade.

The **Show sponsor cards** switch that used to sit in Settings has been taken out with the placements; the setting it wrote is still there, and `SponsorSlotView` still honours it, so it can come back with them.

## Files

```
Glint/
  GlintApp.swift          @main, WindowGroup, MenuBarExtra, AppDelegate
  AppModel.swift           Owns store, displays, power, importer, engine; syncs them
  Models/                  WallpaperItem, PlaybackSettings, DisplayInfo, assignments,
                           AppSettings, Sponsor, Toast
  Services/
    LibraryStore.swift     Library, assignments, settings; state.json in Application Support
    DisplayManager.swift   NSScreen discovery and stable CoreGraphics display ids
    PowerMonitor.swift     Sleep, lock, Low Power Mode, battery polling
    MediaInspector.swift   Size, rotation, frame rate and duration of a file
    GIFTranscoder.swift    GIF → looping H.264 with correct per-frame delays
    VideoTranscoder.swift  One-off re-encode at import
    ThumbnailMaker.swift   JPEG previews and the average tint colour
    ImportService.swift    The pipeline from file or link to a library item
    YouTubeImporter.swift  yt-dlp process, progress parsing, cancellation
    SponsorService.swift   sponsors.json loading and the editable copy
  Wallpaper/
    WallpaperWindow.swift      Borderless, desktop-level, click-through window
    WallpaperSurfaceView.swift `AVSampleBufferDisplayLayer`, the fallback player
                               layer, and the dim layer
    DisplaySurface.swift       One display's window, engine choice and watchdog
    FrameFeeder.swift          Reads the movie, paces it, and loops it
    WallpaperController.swift  One surface per display, paused as a group, occlusion aware
  UI/                      Liquid Glass theme, sidebar, and the four pages
```

Everything you import is copied into `~/Library/Application Support/Glint`. Deleting a wallpaper from the library removes Glint's copy; the file you imported is never touched.


## Updates

Glint checks [`glinterdev/GlintApp`](https://github.com/glinterdev/GlintApp) on GitHub when it opens and once a day. The switch is in Settings → Updates. When a newer release exists, Settings offers **Install**, and nothing is installed without that press.

Installing downloads the release's zip, unpacks it with `ditto`, moves the running copy aside, copies the new `Glint.app` into its place and relaunches. If the copy fails, the old app is put back.

Versions are compared as dotted numbers, so `1.10` is newer than `1.9`. The updater reads only the latest published release, so a draft or a pre-release is never offered.

## Publishing a release

1. Run `sh scripts/make-release.sh 1.0.1`. It builds Release with that version, fails if the built app reports a different one, and writes `build/release/Glint-1.0.1.zip` with `Glint.app` at the top of the zip.
2. On GitHub, create a release tagged `v1.0.1`, publish it (not as a draft or pre-release), and attach the zip.

The version must be higher than the one people already have installed. Builds are signed with *Sign to Run Locally*, so a downloaded copy may need approving in System Settings the first time it opens.

## License

Copyright © 2026 glinterdev. All rights reserved. See [LICENSE](LICENSE). Official builds may be run for personal use; the source and the app may not be copied, modified or redistributed without written permission.
