# Zora Studio

![Zora Studio – an offline darkroom for your photographs](docs/social-preview.png)

### `NO ACCOUNT · NO CLOUD · FREE FOREVER`

**Zora Studio** is a calm, fast, **100% offline** darkroom for photographers on Windows 10/11 (x64) and Android 7.0+. Develop RAW and JPEG photos, fine-tune light, colour, curves and local masks, and export at full resolution up to 4K — with no account, no cloud, no ads, no tracking and no subscription. Everything is computed locally on your device.

| | |
|---|---|
| **Windows installer (recommended)** | [`Zora-Studio-Setup-1.1.10.exe`](https://github.com/Noxii01/Zora-Studio/releases/latest/download/Zora-Studio-Setup-1.1.10.exe) |
| **Windows portable (no install)** | [`Zora-Studio-1.1.10.exe`](https://github.com/Noxii01/Zora-Studio/releases/latest/download/Zora-Studio-1.1.10.exe) |
| **Android APK (Android 7.0+)** | [`Zora-Studio-Android-1.1.10.apk`](https://github.com/Noxii01/Zora-Studio/releases/latest/download/Zora-Studio-Android-1.1.10.apk) |
| **All releases & changelogs** | [GitHub Releases](https://github.com/Noxii01/Zora-Studio/releases) |

> The installer needs no admin rights, creates Desktop and Start menu shortcuts, and preserves your presets, drafts and My Photos library when updating. It is not code-signed yet, so Windows SmartScreen may show *More info → Run anyway* on first launch.

---

## Screenshots

| Start screen | Workspace |
|---|---|
| ![Start screen](docs/screenshot-start.png) | ![Workspace](docs/screenshot-workspace.png) |

| Tone Curve & histogram | Crop & Straighten |
|---|---|
| ![Tone Curve](docs/screenshot-curve.png) | ![Crop & Straighten](docs/screenshot-crop.png) |

| Local masks | Color Grading |
|---|---|
| ![Local masks](docs/screenshot-masking.png) | ![Color Grading](docs/screenshot-grading.png) |

| Effects & detail | Batch export |
|---|---|
| ![Effects](docs/screenshot-effects.png) | ![Batch export](docs/screenshot-batch.png) |

---

## What Zora Studio can do

**Light, colour and tone**
- **Light** — Exposure, Contrast, Highlights, Shadows, Whites, Blacks
- **Color** — Temp, Tint, Vibrance, Saturation
- **Tone Curve** — up to 16 points, 7 presets (S-Curve, Soft, Punch, Matte, Lift…), Luma/RGB histogram behind the curve
- **Color Mixer** — 8-channel HSL mixer
- **Color Grading** — four zones (Shadows, Midtones, Highlights, Global) with colour wheels
- **Effects** — Texture, Clarity, Dehaze, Sharpening, Noise Reduction, vignette (3 styles), grain
- **Live histogram** and exact decimal values: every slider has a typeable numeric field (`.` or `,`)

**Local edits and precision**
- **Masking** (Lightroom-style): **Linear**, **Radial** and **Brush** (up to 16 masks per photo) with Feather, Opacity, Invert and local light/colour sliders; move and resize masks directly on the photo
- **Crop & Straighten**: interactive frame, aspect ratio grid (Original, Free, 1:1, 4:5, 3:2, 16:9), 90° rotation left/right, straighten angle, zoom from Fit to 800%
- **Spot Heal**: remove small blemishes by clicking on the photo, with adjustable brush size and strength
- **Compare / Ratings**: before/after wipe, 1–5 star ratings, pick/reject flags

**RAW, catalogue and projects**
- **RAW import** without native libraries: CR2, CR3, NEF, ARW, DNG, RAF, ORF, RW2, PEF and more - opened from the preview stored inside the RAW file (JPEG, or the uncompressed RGB preview written by Android phone DNGs) with EXIF shooting data and a RAW badge. Normal photo imports open the device gallery; on Android a separate **RAW / DNG…** button lets you browse RAW files from any folder if the gallery hides them
- **49 built-in presets** in 8 groups + **My Presets** (save, delete, survive restarts)
- **Autosaved drafts** — unfinished projects are always saved; closing with unsaved edits asks *Save & close / Export… / Keep as draft & close / Cancel*
- **History + Undo / Redo**, multi-photo selection, **Sync to selected** and **Batch export** (optional `Zora Export` subfolder)
- **Copy / Paste adjustments** — copy the full global look (light, colour, curve, mixer, grading, effects, B&W) to another photo from the File menu, right-click / long-press a photo, or `Ctrl+Shift+C` / `Ctrl+Shift+V`; crop, local masks and Spot Heal stay with each photo, and every paste is a single undoable step
- **In-app camera with live viewfinder (Android / iOS)** - open the camera from New Project, the File menu, the catalog camera button or My Photos; see exactly what you are framing and choose **Photo** (one classic JPEG still) or **Live** (a JPEG still plus a short burst of JPEG motion frames - no MP4/MKV files) right above the shutter. Flash off / auto / on, front/back lens switch, capture progress, then review with **Retake** or **Use photo**; captures are saved to My Photos and the new project's Live Photo switch follows a live capture
- **Live Photo timeline** - a new project has the **Live Photo** switch on by default; for a captured Live Photo its motion frames get a non-destructive timeline (trim, reorder, per-frame duration, cover frame, scrub and play with the current look previewed live) and export as an **animated GIF**; ordinary stills simply never show the timeline. On phones, Live Photos can be captured with the in-app camera or opened from My Photos and get a dedicated **Live** tab
- **Android app** — the same desktop-style workspace adapted for phones and tablets (bottom Photos / Presets / Adjust tabs, plus a Live tab for Live Photos, compact header, exports saved to the Gallery in the `Zora` album); checks GitHub Releases for a newer APK at launch and from Settings → Check for updates; requires Android 7.0 (API 24) or newer
- **Languages**: **English by default**, switchable anytime to **Slovenčina** or **Čeština** on the start screen or in Settings → Language

**Export**
- Full resolution up to 4K, JPEG or PNG, via the native *Save As* dialog; Live Photo timelines also export as animated GIF with every frame graded by the same edit
- Non-destructive: your original stays untouched; crop and all adjustments are applied at export time
- Exports are automatically added to **My Photos**; no watermarks, no limits

### Keyboard shortcuts

| Key | Action |
|---|---|
| `\` (hold) | show the original (Before) |
| `Ctrl+E` | Export at full resolution |
| `Ctrl+O` | Import photos |
| `Ctrl+Z` / `Ctrl+Y` | Undo / Redo |
| `Ctrl+Shift+C` / `Ctrl+Shift+V` | Copy / Paste adjustments |
| `1`–`5` / `0` | set 1–5 stars / clear rating |
| `P` / `X` | Pick / Reject flag |
| `C` / `H` | Compare / Spot Heal |
| `Z` | Fit to screen |
| `←` / `→` | previous / next photo |

---

## Privacy first

No accounts, servers, analytics SDKs, ads or tracking. Fonts, presets and sample photos are bundled locally; Electron only allows a local server at `127.0.0.1:47831`, so your settings and projects stay on your device between launches. Tone Curve and Color Mixer previews run on the GPU via a fragment shader (`shaders/pc_mixer.frag`), while export uses a pure-Dart pipeline (`lib/core/editing/tone_processor.dart`) - preview and export match.

The only network requests are update checks: the Windows app reads `latest.yml` from your configured GitHub release feed, and the Android app asks the public GitHub Releases API for the latest release at launch and from Settings → Check for updates. On Android the APK download opens in your browser; no photo or personal data is ever uploaded.

---

## Mobile / web suite (34 tools)

Alongside the desktop app, this project includes a Flutter app for Android, iOS and Web with **16 editing tools** (Pro Tone Editor, Film Presets, Colour Reveal, Carousel Maker, Panorama Builder, Collage Studio, EXIF Card Studio, Wall Art & Frames, Watermark Studio, Blur & Privacy, Fit & Resize Batch, Before / After, Grid Splitter, Grid Planner, Storyboard, Photo Showcase) and **18 planning tools** (Exposure & ND, Spot Stars, Star Trails, Timelapse, Depth of Field, DOF Table, Hyperfocal Table, Field of View, Subject Distance, Focal Match, Sun Tracker, Moon Tracker, Milky Way, Night Sky Map, Meteor Showers, Shot Planner, Day AR, Night AR). Planning math runs fully offline in Dart, and the **My Photos** library shares images across tools.

---

## Build from source

```powershell
flutter pub get
flutter analyze
flutter test

# Desktop (Windows):
flutter build web -t lib/pc_main.dart --no-web-resources-cdn --no-wasm-dry-run --output build\pc_web
robocopy build\pc_web pc\pc_web /MIR
cd pc
npm.cmd install
npm.cmd run dist
```

Output: `pc/dist/Zora-Studio-Setup-1.1.10.exe` and `pc/dist/Zora-Studio-1.1.10.exe`.

```powershell
# Android APK (requires JDK 17 and the Android SDK):
flutter build apk --release --target lib\android_main.dart
```

Output: `build\app\outputs\flutter-apk\app-release.apk` (Android 7.0 / API 24 and newer).

---

## License

Open source under the **Apache License 2.0** ([`LICENSE`](LICENSE), [`NOTICE`](NOTICE)). The name and logo are covered by [`TRADEMARK.md`](TRADEMARK.md): you may freely use, modify and distribute the code, but derived versions must keep the "Zora Studio" attribution and must not be presented as the official Zora Studio.

Zora is **free forever** — no subscriptions, paywalls, ads, accounts or servers.
