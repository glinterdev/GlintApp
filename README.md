# Glint

A free macOS app that turns your own GIFs, videos and YouTube links into a live desktop wallpaper — with one wallpaper per display, per-display frame rate and resolution, and a Liquid Glass UI. (The sponsorship machinery is still in the code, but no ad or sponsor interface is shown anywhere.)

No screen recording permission is needed. Glint never captures your screen: it plays your own files in a window that sits behind everything else.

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

Copyright © 2026 glinterdev. All rights reserved. See [LICENSE](LICENSE). Official builds may be run for personal use; the source and the app may not be copied, modified or redistributed without written permission.
