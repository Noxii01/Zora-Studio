# Zora Studio

[Zora Studio – your offline darkroom for Windows](https://github.com/Noxii01/Zora-Studio/releases/tag/1.0.0)

**Zora Studio** is a free, fully offline photo editor and colour-grading studio for Windows 10/11 (x64). It pairs a dark, Lightroom-style desktop workspace with a fast local editing pipeline: every adjustment is previewed live, computed on your GPU through a fragment shader, with a pure-Dart CPU pipeline for full-resolution export.

**No account. No cloud. No ads. No tracking. No subscription.** Every photo and every setting stays on your PC — export up to 4K is unlocked, free forever.

![Zora](https://github.com/Noxii01/Zora-Studio/blob/245994525dd02dbed91947d1c4c7f5b7e53b7d18/social-preview.png)

## Editing tools

- **Light** — Exposure, Contrast, Highlights, Shadows, Whites, Blacks
- **Color** — Temperature, Tint, Vibrance, Saturation
- **Tone Curve** — point-based curve editor with double-click reset
- **Color Mixer** — 8-channel HSL mixer
- **Color Grading** — four zones (Shadows, Midtones, Highlights, Global) with HSV colour wheels and sliders
- **Effects** — vignette styles, grain, texture, clarity, dehaze
- **Exact values** — every slider has a typeable numeric field next to it, so you can enter exact values instead of dragging
- **Live histogram** and hold `\` for an instant before/after comparison

## Presets

- **49 built-in presets** grouped by look (Golden Hour, Blue Hour, and more)
- **My Presets** — save your own looks, they survive restarts, and can be deleted with confirmation

## Projects, drafts and safety

- **Start screen** with drafts and saved projects (Continue / Delete), quick photo import, sample photos and a fast-start button
- **Autosaved drafts** — drafts autosave automatically and return to the start screen after a restart; nothing is lost silently
- **Close protection** — if there are unsaved edits, Zora Studio always asks: *Save & close*, *Export…*, *Keep as draft & close*, or *Cancel*
- **My Photos catalogue** with imported, edited and built-in sample photos

## Export

- **Full-resolution JPEG or PNG export** through the native *Save As* dialog, up to 4K
- Export is unlocked and free — no watermarks, no limits, no paywall

## Languages

- **English by default**; **Slovak** is available in Settings → Language, and the choice is remembered

## Installation

Ready-made builds are in the **Releases** section:

- `Zora-Studio-Setup-1.0.0.exe` — Windows 10/11 (x64) installer, in English, no admin rights required. Creates desktop and Start menu shortcuts and can update in place without losing your data.
- `Zora-Studio-1.0.0.exe` — portable version, no installation needed (just double-click).

The installer is not code-signed yet, so Windows SmartScreen may show a warning on first launch ("More info → Run anyway").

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

Preview adjustments for the tone curve and Color Mixer run on the GPU (`shaders/pc_mixer.frag`); full-resolution export uses the pure-Dart `tone_processor.dart` pipeline. There are no network calls, no analytics SDKs, and all fonts and sample photos are bundled.

## Build from source

Requirements: Flutter SDK (stable, Dart 3.14+) and Node.js. From the repository root:

```powershell
flutter pub get
flutter build web -t lib/pc_main.dart --no-web-resources-cdn --no-wasm-dry-run --output build\pc_web
robocopy build\pc_web pc\pc_web /MIR
cd pc
npm.cmd install
npm.cmd run dist

The output lands in pc/dist/:

- Zora-Studio-Setup-1.0.0.exe — installer (NSIS),
- Zora-Studio-1.0.0.exe — portable version.

For development, run cd pc; npm.cmd start (Electron loads pc/pc_web), or run node dev-server.js 8090 in pc/ and open http://127.0.0.1:8090.

Analysis and tests:

lib/
  pc_main.dart          # Zora Studio entry point
  core/
    editing/            # tone model, 49 presets, tone_processor (export pipeline)
    services/           # photo library, picking, export, sample photos
    storage/            # local storage (SharedPreferences)
  features/pc/          # desktop UI: start screen, workspace, panels, dialogs…
shaders/
  pc_mixer.frag         # GPU fragment shader for preview (tone curve + HSL mixer)
assets/                 # Roboto fonts + sample photos
web/                    # Flutter web bootstrap (Electron loads the compiled bundle)
pc/
  main.js               # Electron main: offline server on port 47831, window close, Save As
  preload.js            # secure bridge between Electron and the Flutter workspace
  package.json          # electron-builder config (NSIS + portable)
  build/                # app icon and installer artwork
  dev-server.js         # local server for development
docs/                   # social preview banner and workspace screenshot
test/                   # tone pipeline, workspace, presets, drafts, window close
