# Zora Studio

![Zora Studio – offline darkroom pre tvoje fotografie](docs/social-preview.png)

### `NO ACCOUNT · NO CLOUD · FREE FOREVER`

**Zora Studio** je pokojný, rýchly a **100 % offline** temný ateliér pre fotografov na Windows 10/11 (x64). Vyvíjaj fotky z fotoaparátu (RAW aj JPG), lad svetlo, farbu, krivky a lokálne masky a exportuj v plnom rozlíšení až do 4K — bez účtu, cloudu, reklám, sledovania a predplatného. Všetko sa počíta priamo na tvojom PC.

| | |
|---|---|
| **Inštalátor (odporúčané)** | [`Zora-Studio-Setup-1.1.3.exe`](https://github.com/Noxii01/Zora-Studio/releases/latest/download/Zora-Studio-Setup-1.1.3.exe) |
| **Prenosná verzia (bez inštalácie)** | [`Zora-Studio-1.1.3.exe`](https://github.com/Noxii01/Zora-Studio/releases/latest/download/Zora-Studio-1.1.3.exe) |
| **Všetky vydania a poznámky** | [GitHub Releases](https://github.com/Noxii01/Zora-Studio/releases) |

> Inštalátor je bez práv správcu, vytvorí skratky na ploche aj v Štarte a pri aktualizácii zachová predvoľby, rozpracované projekty aj knižnicu My Photos. Nie je code-signed, preto môže Windows SmartScreen pri prvom spustení zobraziť *More info → Run anyway*.

---

## Pohľad do aplikácie

| Úvodná obrazovka | Pracovný priestor |
|---|---|
| ![Úvodná obrazovka](docs/screenshot-start.png) | ![Pracovný priestor](docs/screenshot-workspace.png) |

| Krivka tónov a histogram | Orezanie a vyrovnanie |
|---|---|
| ![Krivka tónov](docs/screenshot-curve.png) | ![Orezanie a vyrovnanie](docs/screenshot-crop.png) |

| Lokálne masky | Farebné ladenie |
|---|---|
| ![Lokálne masky](docs/screenshot-masking.png) | ![Farebné ladenie](docs/screenshot-grading.png) |

| Efekty a detail | Dávkový export |
|---|---|
| ![Efekty](docs/screenshot-effects.png) | ![Dávkový export](docs/screenshot-batch.png) |

---

## Čo Zora Studio umí

**Svetlo, farba a tón**
- **Light**: Exposure, Contrast, Highlights, Shadows, Whites, Blacks
- **Color**: Temp, Tint, Vibrance, Saturation
- **Tone Curve**: až 16 bodov, 7 predvolieb (S-Curve, Soft, Punch, Matte, Lift…), histogram Jas / RGB v pozadí
- **Color Mixer**: 8-kanálový HSL
- **Color Grading**: štyri zóny (Shadows, Midtones, Highlights, Global) s farebnými kolieskami
- **Effects**: Textura, Clarity, Dehaze, Sharpening, Noise Reduction, vigneta (3 štýly), zrno
- **Živý histogram** a presné desatinné hodnoty: ku každému faderu je číselné pole (`.` aj `,`)

**Lokálne úpravy a presnosť**
- **Masking** (Lightroom-style): **Linear**, **Radial** a **Brush** (až 16 masiek na fotku) s Feather, Opacity, Invert a lokálnymi slidermi svetla a farby; masky sa dajú ťahať a meniť priamo na fotke
- **Crop & Straighten**: interaktívny rám, pomery strán (Original, Free, 1:1, 4:5, 3:2, 16:9), otočenie o 90° vľavo/vpravo, vyrovnanie uhla, zoom 44 % – 800 %
- **Spot Heal**: odstránenie drobných nedokonalostí klikaním na bod, s veľkosťou a silou štetca
- **Compare / Ratings**: pred/po stieracia čiara, hviezdičky 1–5, pick/reject vlajky

**RAW, katalóg a projekty**
- **RAW import** bez natívnych knižníc: CR2, CR3, NEF, ARW, DNG, RAF, ORF, RW2, PEF a ďalšie — z vloženého JPEG náhľadu fotoaparátu s údajmi EXIF a odznakom RAW
- **49 predvolieb** v 8 skupinách + **vlastné predvoľby** (uložiť, zmazať, prežijú reštart)
- **Rozpracované projekty** sa automaticky ukladajú; pri zatváraní s neuloženými zmenami sa aplikácia vždy opýta (*Save & close / Export… / Keep as draft & close / Cancel*)
- **History + Undo / Redo**, hromadný výber fotiek, **Sync to selected** a **Batch export** (voliteľný priečinok `Zora Export`)
- **Jazyk**: predvolená **angličtina**, kedykoľvek prepnuteľná na **Slovenčinu** alebo **Češtinu** na úvodnej obrazovke či v Settings → Language

**Export**
- Plné rozlíšenie až do 4K, JPEG alebo PNG, cez natívny dialóg *Save As*
- Nedeštruktívne: originál zostáva nedotknutý, orez a všetky úpravy sa aplikujú až pri exporte
- Export sa automaticky zaradí do **My Photos**; žiadne vodoznaky ani limity

### Skratky

| Klávesa | Akcia |
|---|---|
| `\` (podržať) | zobraziť originál (Before) |
| `Ctrl+E` | Export v plnom rozlíšení |
| `Ctrl+O` | Import fotiek |
| `Ctrl+Z` / `Ctrl+Y` | Undo / Redo |
| `1`–`5` / `0` | hviezdičky 1–5 / vynulovať hodnotenie |
| `P` / `X` | Pick / Reject vlajka |
| `C` / `H` | Compare / Spot Heal |
| `Z` | Fit (prispôsobiť) |
| `←` / `→` | predchádzajúca / ďalšia fotka |

---

## Ovládače súkromia

Žiadne účty, servery, analytické SDK, reklamy ani sledovanie. Fonty, predvoľby aj ukážkové fotky sú pribalené lokálne; Electron povoľuje iba lokálny server `127.0.0.1:47831`, takže nastavenia a projekty zostávajú medzi spusteniami zachované priamo v zariadení. Náhľad krivky a Color Mixeru beží na GPU cez fragment shader (`shaders/pc_mixer.frag`), export používa čistý Dart pipeline (`lib/core/editing/tone_processor.dart`) — výsledok náhľadu a exportu sa zhoduje.

---

## Mobilná / webová sada (34 nástrojov)

Okrem desktopového Zora Studio obsahuje projekt aj Flutter aplikáciu pre Android, iOS a Web s **16 editačnými** (Pro Tone Editor, Film Presets, Colour Reveal, Carousel Maker, Panorama Builder, Collage Studio, EXIF Card Studio, Wall Art & Frames, Watermark Studio, Blur & Privacy, Fit & Resize Batch, Before / After, Grid Splitter, Grid Planner, Storyboard, Photo Showcase) a **18 plánovacími** nástrojmi (Exposure & ND, Spot Stars, Star Trails, Timelapse, Depth of Field, DOF Table, Hyperfocal Table, Field of View, Subject Distance, Focal Match, Sun Tracker, Moon Tracker, Milky Way, Night Sky Map, Meteor Showers, Shot Planner, Day AR, Night AR). Plánovacie výpočty prebiehajú čisto offline v Dartu; knižnica **My Photos** zdieľa fotky medzi nástrojmi.

---

## Zostavenie zo zdrojov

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

Výsledok: `pc/dist/Zora-Studio-Setup-1.1.3.exe` a `pc/dist/Zora-Studio-1.1.3.exe`.

---

## Licencia

Open source pod **Apache License 2.0** ([`LICENSE`](LICENSE), [`NOTICE`](NOTICE)). Názov a logo upravuje [`TRADEMARK.md`](TRADEMARK.md): kód môžeš voľne používať, upravovať a šíriť, odvodené verzie musia zachovať atribúciu „Zora Studio“ a nesmú sa vydávať za oficiálnu Zora Studio.

Zora je **navždy zadarmo** — bez predplatného, paywallov, reklám, účtov a serverov.
