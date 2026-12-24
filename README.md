# Zora Studio

[Zora Studio - your offline darkroom for Windows](https://github.com/Noxii01/Zora-Studio/releases/latest)

**Zora Studio** is a free, fully offline photo editor and colour-grading studio for Windows 10/11 (x64). It pairs a dark, Lightroom-style desktop workspace with a fast local editing pipeline: every adjustment is previewed live, computed on your GPU through a fragment shader, with a pure-Dart CPU pipeline for full-resolution export — and local masks and camera RAW files are built in.

**No account. No cloud. No ads. No tracking. No subscription.** Every photo and every setting stays on your PC — export up to 4K is unlocked, free forever.

![Zora](https://github.com/Noxii01/Zora-Studio/blob/main/social-preview.png)

## What's new in 1.1.2

- **Čeština (Czech)** — a third interface language in **Settings → Language** and on the start screen; the choice is remembered
- **Local masks** — Linear, Radial and Brush gradients with Feather, Opacity, Invert and local light/colour sliders
- **Camera RAW import** — CR2, CR3, NEF, ARW, DNG, RAF and more, with camera/EXIF info and a RAW badge
- **Instant startup updates** — launch check shows *What's new* with **Install now** or **Later**
- **Faster mask previews** — cached decoded source, direct RGBA frames, smoother sliders, safer memory
- **Friendly update errors** — short clear messages, never raw network details

## Editing tools

- **Light** — Exposure, Contrast, Highlights, Shadows, Whites, Blacks
- **Color** — Temperature, Tint, Vibrance, Saturation
- **Tone Curve** — point-based curve editor with double-click reset
- **Color Mixer** — 8-channel HSL mixer
- **Color Grading** — four zones (Shadows, Midtones, Highlights, Global) with HSV colour wheels and sliders
- **Effects** — vignette styles, grain, texture, clarity, dehaze
- **Masking** — Linear, Radial and Brush masks (up to 16 per photo) with Feather, Opacity, Invert plus local Exposure/Contrast/Highlights/Shadows/Temp/Tint/Saturation/Vibrance/Clarity/Dehaze. Masks are saved in drafts and presets.
- **RAW import** — CR2, CR3, NEF, ARW, DNG, RAF, ORF, RW2, PEF and more, developed from the camera's embedded JPEG preview with an EXIF chip on the photo and a RAW badge in the catalogue. A RAW file without an embedded preview is skipped with a clear message.
- **Exact values** — every slider has a typeable numeric field next to it, so you can enter exact values instead of dragging
- **Live histogram** and hold `\` for an instant before/after comparison

## Presets

- **49 built-in presets** grouped by look (Golden Hour, Blue Hour, and more)
- **My Presets** — save your own looks, they survive restarts, and can be deleted with confirmation
- Presets never wipe a photo's local masks

## Projects, drafts and safety

- **Start screen** with drafts and saved projects (Continue / Delete), quick photo import, sample photos and a fast-start button
- **Autosaved drafts** — drafts autosave automatically and return to the start screen after a restart; nothing is lost silently
- **Close protection** — if there are unsaved edits, Zora Studio always asks: *Save & close*, *Export…*, *Keep as draft & close*, or *Cancel*
- **My Photos catalogue** with imported, edited and built-in sample photos

## Export

- **Full-resolution JPEG or PNG export** through the native *Save As* dialog, up to 4K
- Export is unlocked and free — no watermarks, no limits, no paywall

## Automatic updates

- On launch Zora Studio checks GitHub Releases right away. If a newer version exists it shows a **What's new** card with the release notes and two choices: **Install now** or **Later** (the download continues quietly in the background either way)
- A subtle **New update available** banner shows download progress; once downloaded, **Restart & install** finishes the update, or it installs when you quit
- **Settings → Check for updates** shows the installed version, release notes and **Install now** / **Restart & install**
- Update errors are short and friendly (offline, not published yet, download interrupted) — raw network errors, headers or stack traces are never shown, and a failed automatic check at launch stays silent
- The portable build does not self-update and says so; the Windows installer updates an existing installation in place without touching your presets, drafts or My Photos

## Installation

Ready-made builds are in the **[latest release](https://github.com/Noxii01/Zora-Studio/releases/latest)**:

- `Zora-Studio-Setup-1.1.2.exe` — Windows 10/11 (x64) installer, in English, no admin rights required. Creates desktop and Start menu shortcuts and can update in place without losing your data.
- `Zora-Studio-1.1.2.exe` — portable version, no installation needed (just double-click).
- `latest.yml` and `Zora-Studio-Setup-1.1.2.exe.blockmap` — automatic-update metadata (keep them on the release).

The installer is not code-signed yet, so Windows SmartScreen may show a warning on first launch ("More info → Run anyway").

## Languages

- **English by default**; **Slovak** and **Czech** are available in Settings → Language and on the start screen, and the choice is remembered

## Shortcuts

| Key | Action |
|---|---|
| `\` (hold) | show the original (Before) |
| `Ctrl+E` | export at full resolution |
| `Ctrl+O` | import photos |
| `←` / `→` | previous / next photo |
| `0` | fit to window |

## How it works

Under the hood, Zora Studio is a Flutter UI compiled to a local bundle, wrapped in Electron for the desktop window, close handling and native export. Electron serves the bundle from a local HTTP server at `127.0.0.1:47831` (a fixed port, so `localStorage` remembers presets, drafts and settings across launches). The window close is handled through a secure preload bridge, and export is routed to the native *Save As* dialog.

Preview adjustments for the tone curve and Color Mixer run on the GPU (`shaders/pc_mixer.frag`); full-resolution export uses the pure-Dart `tone_processor.dart` pipeline, which applies local masks after the global look and before vignette and grain. A photo with active masks switches to the complete CPU preview pipeline so the preview always matches the export. That CPU preview path uses a cached decoded, downscaled source (560 px while dragging, 960 px once settled), produces frames directly as RGBA pixels without a JPEG round-trip, disposes previous frames after repaint, coalesces rapid slider moves and refreshes the histogram as soon as a new frame is shown. Camera RAW files are decoded without native libraries: `raw_decoder.dart` scans the container for the largest structurally valid embedded JPEG preview and reads the EXIF shooting data from it. Auto-updates use `electron-updater` with the GitHub provider; no analytics SDKs are bundled, and all fonts and sample photos are local.
