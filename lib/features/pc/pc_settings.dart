import 'package:flutter/foundation.dart';

import '../../core/storage/local_storage.dart';

/// Lightweight desktop preferences shared by the start screen and the
/// develop workspace (language, start-screen behaviour). Stored locally in
/// SharedPreferences — nothing leaves the PC.
class PcSettings extends ChangeNotifier {
  PcSettings._();
  static final PcSettings instance = PcSettings._();

  static const String storeKey = 'zora.pc_settings';
  static const List<String> languages = ['en', 'sk', 'cs'];

  // English is the default on first launch; Slovak and Czech are one click
  // away in Settings → Language (or on the start screen) and the choice is
  // remembered locally.
  String _language = 'en';
  bool _showStartOnLaunch = true;
  bool _showSamples = true;
  bool _showBuiltInPresets = true;
  final Set<String> _hiddenSamples = <String>{};
  bool _loaded = false;

  String get language => _language;
  bool get showStartOnLaunch => _showStartOnLaunch;
  bool get showSamples => _showSamples;
  bool get showBuiltInPresets => _showBuiltInPresets;
  Set<String> get hiddenSamples => Set<String>.unmodifiable(_hiddenSamples);
  bool get isSlovak => _language == 'sk';
  bool get isCzech => _language == 'cs';
  bool get isTranslated => _language != 'en';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final map = LocalStore.getJsonMap(storeKey);
    if (map != null) {
      final lang = map['language']?.toString() ?? 'en';
      _language = languages.contains(lang) ? lang : 'en';
      _showStartOnLaunch = map['showStartOnLaunch'] is bool ? map['showStartOnLaunch'] as bool : true;
      _showSamples = map['showSamples'] is bool ? map['showSamples'] as bool : true;
      _showBuiltInPresets = map['showBuiltInPresets'] is bool ? map['showBuiltInPresets'] as bool : true;
      _hiddenSamples.clear();
      final hidden = map['hiddenSamples'];
      if (hidden is List) {
        for (final e in hidden) {
          final id = e?.toString() ?? '';
          if (id.isNotEmpty) _hiddenSamples.add(id);
        }
      }
    }
  }

  Future<void> _persist() async {
    await LocalStore.setJsonMap(storeKey, {
      'language': _language,
      'showStartOnLaunch': _showStartOnLaunch,
      'showSamples': _showSamples,
      'showBuiltInPresets': _showBuiltInPresets,
      'hiddenSamples': _hiddenSamples.toList(),
    });
  }

  Future<void> setLanguage(String code) async {
    if (!languages.contains(code) || code == _language) return;
    _language = code;
    notifyListeners();
    await _persist();
  }

  Future<void> setShowStartOnLaunch(bool value) async {
    if (_showStartOnLaunch == value) return;
    _showStartOnLaunch = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setShowSamples(bool value) async {
    if (_showSamples == value) return;
    _showSamples = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setShowBuiltInPresets(bool value) async {
    if (_showBuiltInPresets == value) return;
    _showBuiltInPresets = value;
    notifyListeners();
    await _persist();
  }

  /// Hides one bundled sample from the start screen and catalog (samples are
  /// app assets, so "delete" means hide locally; [restoreSamples] brings them
  /// back).
  Future<void> hideSample(String id) async {
    if (id.isEmpty || _hiddenSamples.contains(id)) return;
    _hiddenSamples.add(id);
    notifyListeners();
    await _persist();
  }

  Future<void> restoreSamples() async {
    if (_hiddenSamples.isEmpty) return;
    _hiddenSamples.clear();
    notifyListeners();
    await _persist();
  }
}

/// Shorthand for a translated desktop UI string. English is the key; Slovak
/// and Czech come from the tables below. Unknown strings fall back to English.
String pcT(String en) {
  switch (PcSettings.instance.language) {
    case 'sk':
      return _sk[en] ?? en;
    case 'cs':
      return _cs[en] ?? en;
    default:
      return en;
  }
}

/// Read-only views of the translation tables, used by tests to make sure
/// Slovak and Czech cover the same set of UI strings.
@visibleForTesting
Map<String, String> get pcSkTranslations => _sk;
@visibleForTesting
Map<String, String> get pcCsTranslations => _cs;

const Map<String, String> _sk = {
  // Menus & shell
  'File': 'Súbor',
  'Settings': 'Nastavenia',
  'New Project…': 'Nový projekt…',
  'Open Photos…': 'Otvoriť fotky…',
  'Import Photos…': 'Importovať fotky…',
  'Open Sample Project': 'Otvoriť ukážkový projekt',
  'Back to Start': 'Späť na úvod',
  'Start Screen': 'Úvodná obrazovka',
  'Save Preset…': 'Uložiť predvoľbu…',
  'Export…': 'Exportovať…',
  'Save preset': 'Uložiť predvoľbu',
  'Save Preset': 'Uložiť predvoľbu',
  'Language': 'Jazyk',
  'English': 'Angličtina',
  'Slovenčina': 'Slovenčina',
  'Čeština': 'Čeština',
  'Show start screen on launch': 'Zobrazovať úvodnú obrazovku pri štarte',
  'About Zora Studio': 'O Zora Studio',
  'Start a project': 'Začať projekt',
  'Welcome to Zora Studio': 'Vitaj v Zora Studio',
  'A calm, offline darkroom for your photographs. No account, no cloud, no subscription — everything is rendered on this PC.':
      'Pokojná offline tmavá komora pre tvoje fotografie. Žiadny účet, cloud ani predplatné — všetko sa spracúva na tomto PC.',
  'New Project': 'Nový projekt',
  'Start a new project and load photos': 'Začni nový projekt a načítaj fotky',
  'Open Photos': 'Otvoriť fotky',
  'Pick photos straight into a new project': 'Vyber fotky priamo do nového projektu',
  'Recent photos': 'Nedávne fotky',
  'Samples & My Photos': 'Ukážky a Moje fotky',
  'Sample': 'Ukážka',
  'Imported': 'Importované',
  'Edited': 'Upravené',
  'My Photos': 'Moje fotky',
  'Quick start': 'Rýchly štart',
  'New project → choose photos → develop → export.':
      'Nový projekt → vyber fotky → uprav → exportuj.',
  'Pick any photo below to jump straight into the workspace.':
      'Klikni na ktorúkoľvek fotku nižšie a hneď sa dostaneš do pracovnej plochy.',
  'Everything runs locally on this PC. No account, no cloud, free forever.':
      'Všetko beží lokálne na tomto PC. Žiadny účet, cloud ani poplatky — navždy zadarmo.',
  'Free forever · offline': 'Navždy zadarmo · offline',
  'No photos yet': 'Zatiaľ žiadne fotky',
  'Create a new project to load photos from this PC.':
      'Vytvor nový projekt a načítaj fotky z tohto PC.',
  'New project': 'Nový projekt',
  'Project name': 'Názov projektu',
  'Untitled Project': 'Projekt bez názvu',
  'Photos': 'Fotky',
  'Choose photos…': 'Vybrať fotky…',
  'Choose a few photos to start the project. They are saved to My Photos automatically.':
      'Vyber niekoľko fotiek do projektu. Automaticky sa uložia do Moje fotky.',
  'Create project': 'Vytvoriť projekt',
  'Cancel': 'Zrušiť',
  'Close': 'Zavrieť',
  'Live Photo': 'Live Photo',
  'STUDIO · DEVELOP': 'STUDIO · VÝVOJ',
  'Use File → Save Preset to keep a look for later.':
      'Použi Súbor → Uložiť predvoľbu, ak si chceš vzhľad odložiť na neskôr.',
  'Version': 'Verzia',
  'offline-first photo suite': 'offline fotografická sada',
  'Lightroom-style develop · 49 presets · exports up to 4K, free forever. No accounts, no ads, no servers.':
      'Vývoj v štýle Lightroomu · 49 predvolieb · export až do 4K, navždy zadarmo. Bez účtov, reklám a serverov.',
  'OK': 'OK',

  // Workspace top bar & toasts
  'Import': 'Import',
  'Before': 'Pred',
  'Reset': 'Reset',
  'Export': 'Export',
  'Import photos (Ctrl+O)': 'Importovať fotky (Ctrl+O)',
  'Show the original (hold the backslash key)': 'Zobraziť originál (podrž backslash)',
  'Reset every adjustment': 'Vynulovať všetky úpravy',
  'Export at full resolution (Ctrl+E)': 'Exportovať v plnom rozlíšení (Ctrl+E)',
  'Adjustments reset': 'Úpravy vynulované',
  'Save preset…': 'Uložiť predvoľbu…',
  'Save the current look as a reusable preset': 'Uložiť aktuálny vzhľad ako predvoľbu',
  'Preset name': 'Názov predvoľby',
  'My Preset': 'Moja predvoľba',
  'Save': 'Uložiť',
  'Preset saved to My Presets': 'Predvoľba uložená do Mojej predvoľby',
  'Preset saved': 'Predvoľba uložená',
  'Saved to My Presets': 'Uložené do Moje predvoľby',
  'Give the preset a name': 'Zadaj názov predvoľby',
  'Name': 'Názov',
  'Import complete': 'Import hotový',
  'No photo to export': 'Nie je fotka na export',
  'Workspace': 'Pracovná plocha',
  'Adjust something first to save a preset': 'Najprv niečo uprav, aby sa dala uložiť predvoľba',
  'Zone hidden · tap the eye to restore it': 'Zóna skrytá · obnovíš ju kliknutím na oko',
  'Drag the wheel for hue & saturation; use the sliders for fine control.':
      'Potiahni koliesko pre odtieň a sýtosť; presné doladenie je na posuvníkoch.',

  // Panels / sections
  'Catalog': 'Katalóg',
  'Presets': 'Predvoľby',
  'Adjust': 'Upraviť',
  'Select a photo to adjust': 'Vyberte fotku na úpravu.',
  'Current look': 'Aktuálny vzhľad',
  'Histogram': 'Histogram',
  'Look': 'Vzhľad',
  'Preset': 'Predvoľba',
  'Light': 'Svetlo',
  'Color': 'Farba',
  'Tone Curve': 'Krivka tónov',
  'Color Mixer': 'Miešanie farieb',
  'Color Grading': 'Farebné ladenie',
  'Effects': 'Efekty',
  'Shadows': 'Tiene',
  'Midtones': 'Stredné tóny',
  'Highlights': 'Svetlá',
  'Global': 'Globálne',
  'Shadows wheel': 'Koleso tieňov',
  'Midtones wheel': 'Koleso stredných tónov',
  'Highlights wheel': 'Koleso svetiel',
  'Global wheel': 'Globálne koleso',
  'Hue': 'Odtieň',
  'Saturation': 'Sýtosť',
  'Luminance': 'Jas',
  'Amount': 'Miera',
  'Texture': 'Textúra',
  'Clarity': 'Čistota',
  'Dehaze': 'Odstrániť opar',
  'Vignette': 'Vineta',
  'Midpoint': 'Stred',
  'Roundness': 'Zaoblenie',
  'Feather': 'Prechod',
  'Grain': 'Zrno',
  'Color mode': 'Režim farby',
  'B&W': 'Čiernobiela',
  'Toggle zone': 'Prepnúť zónu',
  'Reset zone': 'Resetovať zónu',
  'Vignette style': 'Štýl vinety',
  'Highlight Priority': 'Priorita svetiel',
  'Color Priority': 'Priorita farieb',
  'Paint Overlay': 'Prekrytie',
  'My Presets': 'Moje predvoľby',
  'Fit': 'Prispôsobiť',
  'Exposure': 'Expozícia',
  'Contrast': 'Kontrast',
  'Whites': 'Biele',
  'Blacks': 'Čierne',
  'Temp': 'Teplota',
  'Tint': 'Odtieň',
  'Vibrance': 'Živosť',
  'Red': 'Červená',
  'Orange': 'Oranžová',
  'Yellow': 'Žltá',
  'Green': 'Zelená',
  'Aqua': 'Akvamarín',
  'Blue': 'Modrá',
  'Purple': 'Fialová',
  'Magenta': 'Purpurová',
  'Original': 'Originál',
  'Original · no adjustments': 'Originál · bez úprav',
  'Custom look': 'Vlastný vzhľad',
  'Non-destructive': 'Nedeštruktívne',
  'parameters · non-destructive': 'parametrov · nedeštruktívne',
  'No photo selected': 'Nie je vybraná fotka',
  'RGB composite · input → output': 'RGB zloženie · vstup → výstup',
  'Double-click to reset': 'Dvojklikom resetuješ',
  '8-channel mixer': '8-kanálový mixér',
  'Exports are rendered on this PC at full resolution and filed in My Photos.':
      'Exporty sa vykresľujú na tomto PC v plnom rozlíšení a ukladajú do Moje fotky.',
  'NO ACCOUNT · NO CLOUD · FREE FOREVER': 'BEZ ÚČTU · BEZ CLOUDU · NAVŽDY ZADARMO',
  'Local render · scroll to zoom · double-click 100%': 'Lokálne vykreslenie · kolieskom priblížiš · dvojklik 100 %',
  'No photos yet.\nImport a file to begin.': 'Zatiaľ žiadne fotky.\nZačni importom súboru.',
  'Import a photo to start developing': 'Importuj fotku a začni upravovať',
  'BEFORE · ORIGINAL': 'PRED · ORIGINÁL',
  'AFTER · EDITED': 'PO · UPRAVENÉ',
  'Rendering curve & colour mixer…': 'Vykresľujem krivku a miešanie farieb…',
  'Saved to Photos: ': 'Uložené do galérie: ',

  // Export dialog
  'Full-resolution render on this PC': 'Vykreslenie v plnom rozlíšení na tomto PC',
  'File name': 'Názov súboru',
  'Format': 'Formát',
  'PNG · lossless': 'PNG · bezstratový',
  'JPEG · camera-ready': 'JPEG · pripravený na zdieľanie',
  'Quality': 'Kvalita',
  'Size': 'Veľkosť',
  'Original size': 'Pôvodná veľkosť',
  'Export photo': 'Exportovať fotku',
  'Exporting…': 'Exportuje sa…',
  'Saved': 'Uložené',
  'Export complete · filed in My Photos': 'Export hotový · uložené v Moje fotky',
  'Export failed': 'Export zlyhal',
  'Enter a file name.': 'Zadaj názov súboru.',
  'Export again': 'Exportovať znova',

  // Projects, drafts & preset deletion
  'Save Project': 'Uložiť projekt',
  'Save & close': 'Uložiť a zavrieť',
  'Keep as draft & close': 'Nechať rozpracované a zavrieť',
  'Save your project before closing?': 'Uložiť rozrobený projekt pred zatvorením?',
  'You have unsaved edits in this project. Save it, export the photo, or close and keep it as a draft on the start screen — you can continue or delete it there whenever you want.':
      'Máš v tomto projekte neuložené úpravy. Môžeš ho uložiť, exportovať fotku alebo zavrieť a nechať ho ako rozpracovaný projekt na úvodnej obrazovke — tam v ňom môžeš kedykoľvek pokračovať alebo ho zmazať.',
  'If you close without saving or exporting, the project stays on the start screen as a draft so nothing is lost.':
      'Ak zavrieš bez uloženia alebo exportu, projekt ti zostane na úvodnej obrazovke ako rozpracovaný, takže nič sa nestratí.',
  'Project saved · find it on the start screen': 'Projekt uložený · nájdeš ho na úvodnej obrazovke',
  'Project saved': 'Projekt uložený',
  'Adjust something first to save the project': 'Najprv niečo uprav, aby sa dal projekt uložiť',
  'Delete preset?': 'Zmazať predvoľbu?',
  'This preset will be removed from My Presets. Photos that use it keep their current look.':
      'Táto predvoľba sa odstráni z Mojej predvoľby. Fotky, ktoré ju používajú, si ponechajú svoj aktuálny vzhľad.',
  'Delete preset': 'Zmazať predvoľbu',
  'Delete': 'Zmazať',
  'Preset deleted': 'Predvoľba zmazaná',
  'Delete unfinished project?': 'Zmazať rozrobený projekt?',
  'Project': 'Projekt',
  'and its edits will be removed from this PC. The original photos stay in My Photos.':
      'a jeho úpravy sa odstránia z tohto PC. Pôvodné fotky zostanú v Moje fotky.',
  'Delete project': 'Zmazať projekt',
  'Project deleted': 'Projekt zmazaný',
  'Unfinished projects': 'Rozrobené projekty',
  'Continue where you left off, or delete a project you no longer need':
      'Pokračuj tam, kde si skončil, alebo zmaž projekt, ktorý už nepotrebuješ',
  'Continue': 'Pokračovať',
  'Scroll drafts left': 'Posunúť projekty doľava',
  'Scroll drafts right': 'Posunúť projekty doprava',
  'SAVED': 'ULOŽENÉ',
  'DRAFT': 'ROZPRACOVANÉ',
  'edited photo': 'upravená fotka',
  'edited photos': 'upravené fotky',

  // Automatic updates
  'Check for updates…': 'Skontrolovať aktualizácie…',
  'Check for updates': 'Skontrolovať aktualizácie',
  'Zora Studio updates': 'Aktualizácie Zora Studio',
  'Installed version': 'Nainštalovaná verzia',
  'Automatic updates are available in the installed desktop app.':
      'Automatické aktualizácie sú dostupné v nainštalovanej desktopovej aplikácii.',
  'Check for the latest version on GitHub.': 'Skontroluj najnovšiu verziu na GitHube.',
  'Checking for updates…': 'Kontrolujem aktualizácie…',
  'You are up to date': 'Máš najnovšiu verziu',
  'New update available': 'Dostupná nová aktualizácia',
  'Downloading update…': 'Sťahujem aktualizáciu…',
  'It downloads in the background. You can keep editing.': 'Sťahuje sa na pozadí. Môžeš ďalej upravovať fotky.',
  'Update ready to install': 'Aktualizácia je pripravená na inštaláciu',
  'Restart to finish installing': 'Reštartuj aplikáciu a dokonči inštaláciu',
  'Your presets, drafts and settings stay untouched.': 'Tvoje predvoľby, rozpracované projekty a nastavenia zostanú zachované.',
  'The update installs automatically when you quit.': 'Aktualizácia sa nainštaluje automaticky pri ukončení aplikácie.',
  'Restart & install': 'Reštartovať a nainštalovať',
  'Later': 'Neskôr',
  'Hide': 'Skryť',
  'Check again': 'Skontrolovať znova',
  'Update check failed': 'Kontrola aktualizácií zlyhala',
  'Check your internet connection and try again.': 'Skontroluj pripojenie na internet a skús to znova.',
  'What\'s new': 'Čo je nové',
  'What\'s new in Zora Studio': 'Čo je nové v Zora Studio',
  'Install now': 'Nainštalovať teraz',
  'Installing as soon as the download finishes.': 'Nainštaluje sa hneď po stiahnutí.',
  'It downloads in the background. Zora Studio restarts to finish installing.':
      'Sťahuje sa na pozadí. Zora Studio sa reštartuje a dokončí inštaláciu.',
  'Bug fixes, performance improvements and new features.':
      'Opravy chýb, rýchlejšie fungovanie a nové funkcie.',
  'No published update was found yet. You are running the newest available version.':
      'Zatiaľ nie je zverejnená žiadna aktualizácia. Máš najnovšiu dostupnú verziu.',
  'Couldn\'t reach GitHub. Check your internet connection and try again.':
      'Nepodarilo sa spojiť s GitHubom. Skontroluj pripojenie na internet a skús to znova.',
  'The update could not be downloaded. Check your internet connection and try again.':
      'Aktualizáciu sa nepodarilo stiahnuť. Skontroluj pripojenie na internet a skús to znova.',
  'Couldn\'t check for updates right now. Please try again later.':
      'Teraz sa nepodarilo skontrolovať aktualizácie. Skús to prosím neskôr.',
  'Download APK': 'Stiahnuť APK',
  'Download in your browser, then confirm installation on your device. Your presets, drafts and photos stay untouched.':
      'Stiahne sa v prehliadači, inštaláciu potvrdíš na zariadení. Tvoje predvoľby, rozpracované projekty a fotky zostanú zachované.',
  'Couldn\'t open the browser. Open the GitHub release page and download the APK manually.':
      'Nepodarilo sa otvoriť prehliadač. Otvor stránku vydania na GitHube a stiahni APK ručne.',

  // Masking (local adjustments)
  'Masking': 'Maskovanie',
  'Done': 'Hotovo',
  'Linear': 'Lineárna',
  'Radial': 'Kruhová',
  'Brush': 'Štetec',
  'Gradient': 'Prechod',
  'Paint': 'Maľovanie',
  'Invert': 'Obrátiť',
  'Opacity': 'Krytie',
  'Local adjustments': 'Lokálne úpravy',
  'Hide mask': 'Skryť masku',
  'Show mask': 'Zobraziť masku',
  'Delete mask': 'Zmazať masku',
  'Mask limit reached · 16 masks per photo': 'Dosiahnutý limit masiek · 16 masiek na fotku',
  'Local adjustments: brighten a sky, darken the background or paint light only where you want it.':
      'Lokálne úpravy: presvetli oblohu, stmav pozadie alebo namaľuj svetlo len tam, kde ho chceš.',
  'Pick a tool, then drag or paint on the photo.': 'Vyber nástroj a potom potiahni alebo namaľuj priamo na fotke.',
  'Drag on the photo: from where the effect starts to where it is strongest.':
      'Potiahni po fotke: od miesta, kde efekt začína, po miesto, kde je najsilnejší.',
  'Drag on the photo from the centre outwards to set the size.':
      'Potiahni po fotke od stredu smerom von a nastav veľkosť.',
  'Paint on the photo. Each stroke becomes its own mask.':
      'Maľuj po fotke. Každý ťah sa uloží ako samostatná maska.',
  'Drag the pins on the photo to move or resize this mask.':
      'Ťahaj bodky na fotke a masku tak posunieš alebo zmeníš jej veľkosť.',
  'No masks yet. Linear, Radial and Brush appear here once placed.':
      'Zatiaľ žiadne masky. Lineárna, Kruhová a Štetec sa tu objavia po umiestnení.',

  // RAW files
  'Open camera RAW files too (CR2, CR3, NEF, ARW, DNG, RAF…).':
      'Otváraj aj RAW súbory z fotoaparátu (CR2, CR3, NEF, ARW, DNG, RAF…).',
  'Masking in the right panel brightens a sky or paints local light.':
      'Maskovanie v pravom paneli presvetlí oblohu alebo namaľuje lokálne svetlo.',
  'JPEG, PNG, WebP and camera RAW (CR2, CR3, NEF, ARW, DNG, RAF…) are supported. Pick photos from your gallery, or use RAW / DNG… to browse RAW files on Android. RAW files open from the preview inside the file.':
      'Podporované sú JPEG, PNG, WebP a fotoaparátové RAW (CR2, CR3, NEF, ARW, DNG, RAF…). Fotky vyberieš z galérie alebo pre RAW súbory použi tlačidlo RAW / DNG… (Android). RAW sa otvára z náhľadu uloženého priamo v súbore.',
  'RAW / DNG…': 'RAW / DNG…',
  'RAW files are opened from the preview stored inside the file — no template or preset is needed. If a RAW has no preview, choose another photo.':
      'RAW sa otvára z náhľadu uloženého priamo v súbore — nepotrebuješ žiadnu predlohu ani predvoľbu. Ak RAW náhľad nemá, vyber inú fotku.',
  'RAW file · edited from the embedded camera preview':
      'RAW súbor · upravované z vloženého náhľadu fotoaparátu',
  'This RAW has no embedded preview': 'Tento RAW nemá vložený náhľad',
  'RAW without preview skipped': 'RAW bez náhľadu preskočený',
  'PRESET': 'PREDVOĽBA',
  'LOOK': 'VZHĽAD',

  // Photo deletion & new-project options
  'Open': 'Otvoriť',
  'Delete photo…': 'Zmazať fotku…',
  'Hide sample…': 'Skryť ukážku…',
  'Delete photo?': 'Zmazať fotku?',
  'Hide sample photo?': 'Skryť ukážkovú fotku?',
  'This photo will be removed from My Photos on this PC. Original files are not affected.':
      'Táto fotka sa odstráni z Mojej fotky na tomto PC. Pôvodné súbory zostanú nedotknuté.',
  'This bundled sample will be hidden from the start screen and catalog. You can restore hidden samples in Settings.':
      'Táto ukážková fotka sa skryje z úvodnej obrazovky a katalógu. Skryté ukážky môžeš obnoviť v Nastaveniach.',
  'Photo deleted': 'Fotka zmazaná',
  'Sample hidden': 'Ukážka skrytá',
  'Restore sample photos': 'Obnoviť ukážkové fotky',
  'In this project': 'V tomto projekte',
  'Show sample photos': 'Zobraziť ukážkové fotky',
  'Bundled examples appear in the catalog.': 'Ukážky sa zobrazia v katalógu.',
  'Show built-in presets': 'Zobraziť zabudované predvoľby',
  'Ready-made looks appear together with My Presets.':
      'Pripravené vzhľady sa zobrazia spolu s Mojimi predvoľbami.',
  'My Photos and My Presets are always shown.':
      'Moje fotky a Moje predvoľby sa zobrazujú vždy.',
  'Built-in presets are hidden in this project.': 'Zabudované predvoľby sú v tomto projekte skryté.',

  // Crop & Straighten + History + Detail
  'Crop & Straighten': 'Orezanie a vyrovnanie',
  'Crop': 'Orezať',
  'Rotate 90°': 'Otočiť o 90°',
  'Aspect': 'Pomer strán',
  'Free': 'Voľný',
  'Straighten': 'Vyrovnať',
  'Non-destructive crop and straighten. Exports use the cropped frame.':
      'Nedeštruktívne orezanie a vyrovnanie. Export použije orezaný rám.',
  'Drag inside the frame to move; drag corners or edges to resize.':
      'Potiahni vnútri rámčeka na presun; potiahni rohy alebo okraje na zmenu veľkosti.',
  'History': 'História',
  'Undo': 'Späť',
  'Redo': 'Vpred',
  'No history yet': 'Zatiaľ žiadna história',
  'Press Ctrl+Z to undo and Ctrl+Y to redo. Steps are kept while this project is open.':
      'Ctrl+Z vráti krok späť a Ctrl+Y ho obnoví. Kroky zostávajú, kým je projekt otvorený.',
  'Undo (Ctrl+Z)': 'Späť (Ctrl+Z)',
  'Redo (Ctrl+Y)': 'Vpred (Ctrl+Y)',
  'Opened state': 'Po otvorení',
  'Adjustments': 'Úpravy',
  'Preset amount': 'Sila predvoľby',
  'Reset all': 'Vynulovať všetko',
  'Copy adjustments': 'Kopírovať úpravy',
  'Paste adjustments': 'Vložiť úpravy',
  'Adjustments copied': 'Úpravy skopírované',
  'Adjustments pasted': 'Úpravy vložené',
  'Detail': 'Detaily',
  'Sharpening': 'Doostrenie',
  'Noise Reduction': 'Potlačenie šumu',
  'Color Noise Reduction': 'Potlačenie farebného šumu',
  // Spot heal, compare, ratings & batch
  'Spot Heal': 'Retuš bodov',
  'Heal': 'Retušovať',
  'Spots': 'Bodky',
  'Heal size': 'Veľkosť retuše',
  'Heal strength': 'Sila retuše',
  'Spot limit reached': 'Dosiahnutý limit bodov',
  'Click the photo to heal a blemish. Right-click a spot to remove it.':
      'Kliknutím na fotku odstránite škvrnu. Pravým kliknutím na bod ho odstránite.',
  'Each dab borrows colour from the ring around it. Size and strength apply to the next dab; Undo removes dabs one by one.':
      'Každý bod prevzia farbu z prstenca okolo seba. Veľkosť a sila platia pre ďalší bod; Späť odstraňuje body po jednom.',
  'Compare': 'Porovnať',
  'Compare before and after (C)': 'Porovnať pred a po (C)',
  'BEFORE': 'PRED',
  'AFTER': 'PO',
  'Rate': 'Hodnotiť',
  'Pick': 'Vybraná',
  'Reject': 'Zamietnuť',
  'Batch': 'Dávka',
  'Batch export': 'Dávkový export',
  'Batch export…': 'Dávkový export…',
  'Batch Export…': 'Dávkový export…',
  'Ctrl+click photos in the catalog to select them for syncing or batch export.':
      'Ctrl+kliknutím vyberte fotky v katalógu na synchronizáciu alebo dávkový export.',
  'Select for batch (Ctrl+click)': 'Vybrať do dávky (Ctrl+kliknutie)',
  'Select for batch': 'Vybrať do dávky',
  'Remove from batch': 'Odobrať z dávky',
  '1 photo selected': 'Vybraná 1 fotka',
  'photos selected': 'vybrané fotky',
  'Sync to selected': 'Preniesť na vybrané',
  'Select all': 'Vybrať všetko',
  'Clear': 'Vyčistiť',
  'Batch export uses the': 'Dávkový export použije',
  'when nothing is selected.': 'keď nič nie je vybrané.',
  "Sync copies this photo's look to the selected photos and keeps each photo's own crop.":
      'Synchronizácia prenesie vzhľad tejto fotky na vybrané fotky a každá fotka si ponechá svoj vlastný orez.',
  'Select photos with Ctrl+click to sync': 'Vyberte fotky s Ctrl+kliknutím na synchronizáciu',
  'Adjust the current photo first': 'Najprv upravte aktuálnu fotku',
  'Synced look to': 'Vzhľad prenesený na',
  'Synced look': 'Prenesený vzhľad',
  'Nothing to export yet': 'Zatiaľ nie je čo exportovať',
  'Output size': 'Veľkosť výstupu',
  'photo': 'fotka',
  'photos': 'fotky',
  'rendered offline on this PC': 'vykreslené offline na tomto PC',
  'Output size follows each photo and its crop.': 'Veľkosť výstupu sa riadi každou fotkou a jej orezom.',
  'First photo': 'Prvá fotka',
  'Destination': 'Cieľ',
  'Ask where to save each file': 'Spýtať sa, kam uložiť každý súbor',
  'Choose folder…': 'Vybrať priečinok…',
  'Pick a folder once and every photo lands there, or leave it empty to choose a location per photo.':
      'Vyberte priečinok raz a všetky fotky skončia tam, alebo ho nechajte prázdny a miesto vyberte pre každú fotku.',
  'No folder chosen — each photo will ask where to save.':
      'Žiadny priečinok nebol vybraný — každá fotka sa opýta, kam ju uložiť.',
  'Each finished file was sent to its own save dialog.':
      'Každý hotový súbor sa poslal do vlastného dialógu na uloženie.',
  'Saved to': 'Uložené do',
  'Saved to your gallery in the Zora album.': 'Uložené do galérie v albume Zora.',
  'Gallery · Zora album': 'Galéria · album Zora',
  'Every finished photo is saved to your gallery in the Zora album.':
      'Každá hotová fotka sa uloží do galérie v albume Zora.',
  'Exported': 'Exportované',
  'Failed': 'Zlyhalo',
  'Exporting': 'Exportuje sa',
  // Batch export folder checkbox
  'Create a "Zora Export" folder': 'Vytvoriť priečinok Zora Export',
  'Choose a destination folder first to create the export folder.':
      'Ak chcete vytvoriť priečinok pre export, najprv vyberte cieľový priečinok.',
  // Crop zoom, rotate buttons & tone-curve tools
  'Zoom': 'Priblíženie',
  'Rotate 90° left': 'Otočiť o 90° vľavo',
  'Rotate 90° right': 'Otočiť o 90° vpravo',
  'Scroll to zoom over the photo; drag outside the frame (or with the right mouse button) to pan.':
      'Kolieskom myši priblížte fotografiu; posuniete ju ťahaním mimo rámu (alebo pravým tlačidlom myši).',
  'Luma': 'Jas',
  'Curve presets': 'Predvoľby krivky',
  'S-Curve': 'S-krivka',
  'Soft': 'Jemná',
  'Punch': 'Kontrast',
  'Matte': 'Matná',
  'Lift': 'Zosvetliť',
  'Darken': 'Stmaviť',
  'Click the grid to add a point and drag it to shape the curve. Double-click a point to reset it to the diagonal, right-click a point to remove it.':
      'Kliknutím do mriežky pridáte bod a potiahnutím ho upravíte krivku. Dvojklikom na bod ho vrátite na diagonálu, pravým kliknutím na bod ho odstránite.',
  // Live Photo timeline & motion export
  'Pause': 'Pauza',
  'Play': 'Prehrať',
  'Scrub': 'Posun časom',
  'Frame': 'Snímka',
  'Cover': 'Titulka',
  'Trimmed': 'Vystrihnutá',
  'Included': 'Zahrnutá',
  'Set cover': 'Nastaviť titulku',
  'Move left': 'Posunúť vľavo',
  'Move right': 'Posunúť vpravo',
  'Frame duration': 'Trvanie snímky',
  'frames included': 'snímok zahrnutých',
  'Trim, reorder and set how long each frame plays. Export → GIF saves the edited motion.':
      'Orež, preusporiadaj a nastav, ako dlho sa každá snímka prehráva. Export → GIF uloží upravený pohyb.',
  'Still image': 'Statická fotka',
  'Live Photo timeline': 'Časová os Live Photo',
  'This photo has no Live Photo motion timeline.':
      'Táto fotka nemá časovú os pohybu Live Photo.',
  'GIF · live motion': 'GIF · živý pohyb',
  'Live': 'Live',
  'Choose from My Photos': 'Vybrať z Moje fotky',
  'Photo': 'Fotka',
  'Capture Live Photo': 'Nasnímať Live Photo',
  'Recording Live Photo…': 'Nahrávam Live Photo…',
  'Live Photo capture is not available right now':
      'Nahrávanie Live Photo teraz nie je dostupné',
  'No photos in My Photos yet. Import or capture one first.':
      'V Moje fotky ešte nie sú žiadne fotky. Najprv jednu naimportuj alebo nafoť.',
  'Show the motion timeline for live photos in the editor.':
      'Zobraziť časovú os pohybu pre live fotky v editore.',
  // In-app camera (photo + Live Photo viewfinder)
  'Camera': 'Fotoaparát',
  'Camera…': 'Fotoaparát…',
  'Flip camera': 'Otočiť fotoaparát',
  'Flash off': 'Blesk vypnutý',
  'Flash auto': 'Blesk automaticky',
  'Flash on': 'Blesk zapnutý',
  'Close camera': 'Zavrieť fotoaparát',
  'Single still photo': 'Jedna statická fotka',
  'Live Photo · short motion burst': 'Live Photo · krátky pohybový záber',
  'Camera is starting…': 'Spúšťam fotoaparát…',
  'Taking photo…': 'Fotím…',
  'Capture failed. Please try again.': 'Snímanie zlyhalo. Skús to znova.',
  'Try again': 'Skúsiť znova',
  'Retake': 'Znova nasnímať',
  'Use photo': 'Použiť fotku',
  'Take photo': 'Odfotiť',
  'frames': 'snímky',
  'Camera unavailable': 'Fotoaparát nie je dostupný',
  'Camera permission is required. Allow camera access in Settings and try again.':
      'Fotoaparát potrebuje povolenie. Povoľ prístup ku kamere v Nastaveniach a skús to znova.',
  'No camera was found on this device.': 'V tomto zariadení sa nenašiel žiadny fotoaparát.',
  'Camera is not available on this device.': 'Fotoaparát nie je v tomto zariadení dostupný.',
  'Take photo with the in-app camera': 'Odfotiť fotoaparátom v aplikácii',
  'Photo saved to My Photos': 'Fotka uložená do Moje fotky',
  'Live Photo saved to My Photos': 'Live Photo uložená do Moje fotky',
};

const Map<String, String> _cs = {
  // Menus & shell
  'File': 'Soubor',
  'Settings': 'Nastavení',
  'New Project…': 'Nový projekt…',
  'Open Photos…': 'Otevřít fotky…',
  'Import Photos…': 'Importovat fotky…',
  'Open Sample Project': 'Otevřít ukázkový projekt',
  'Back to Start': 'Zpět na úvod',
  'Start Screen': 'Úvodní obrazovka',
  'Save Preset…': 'Uložit předvolbu…',
  'Export…': 'Exportovat…',
  'Save preset': 'Uložit předvolbu',
  'Save Preset': 'Uložit předvolbu',
  'Language': 'Jazyk',
  'English': 'Angličtina',
  'Slovenčina': 'Slovenština',
  'Čeština': 'Čeština',
  'Show start screen on launch': 'Zobrazovat úvodní obrazovku při spuštění',
  'About Zora Studio': 'O Zora Studio',
  'Start a project': 'Začít projekt',
  'Welcome to Zora Studio': 'Vítejte v Zora Studio',
  'A calm, offline darkroom for your photographs. No account, no cloud, no subscription — everything is rendered on this PC.':
      'Klidná offline temná komora pro tvé fotografie. Žádný účet, cloud ani předplatné — vše se zpracovává na tomto PC.',
  'New Project': 'Nový projekt',
  'Start a new project and load photos': 'Začni nový projekt a načti fotky',
  'Open Photos': 'Otevřít fotky',
  'Pick photos straight into a new project': 'Vyber fotky přímo do nového projektu',
  'Recent photos': 'Nedávné fotky',
  'Samples & My Photos': 'Ukázky a Moje fotky',
  'Sample': 'Ukázka',
  'Imported': 'Importované',
  'Edited': 'Upravené',
  'My Photos': 'Moje fotky',
  'Quick start': 'Rychlý start',
  'New project → choose photos → develop → export.':
      'Nový projekt → vyber fotky → uprav → exportuj.',
  'Pick any photo below to jump straight into the workspace.':
      'Klikni na jakoukoli fotku níže a hned se dostaneš do pracovní plochy.',
  'Everything runs locally on this PC. No account, no cloud, free forever.':
      'Vše běží lokálně na tomto PC. Žádný účet, cloud ani poplatky — navždy zdarma.',
  'Free forever · offline': 'Navždy zdarma · offline',
  'No photos yet': 'Zatím žádné fotky',
  'Create a new project to load photos from this PC.':
      'Vytvoř nový projekt a načti fotky z tohoto PC.',
  'New project': 'Nový projekt',
  'Project name': 'Název projektu',
  'Untitled Project': 'Projekt bez názvu',
  'Photos': 'Fotky',
  'Choose photos…': 'Vybrat fotky…',
  'Choose a few photos to start the project. They are saved to My Photos automatically.':
      'Vyber několik fotek do projektu. Automaticky se uloží do Mých fotek.',
  'Create project': 'Vytvořit projekt',
  'Cancel': 'Zrušit',
  'Close': 'Zavřít',
  'Live Photo': 'Live Photo',
  'STUDIO · DEVELOP': 'STUDIO · VÝVOJ',
  'Use File → Save Preset to keep a look for later.':
      'Použij Soubor → Uložit předvolbu, pokud si chceš vzhled odložit na později.',
  'Version': 'Verze',
  'offline-first photo suite': 'offline fotografická sada',
  'Lightroom-style develop · 49 presets · exports up to 4K, free forever. No accounts, no ads, no servers.':
      'Vývoj ve stylu Lightroomu · 49 předvoleb · export až do 4K, navždy zdarma. Bez účtů, reklam a serverů.',
  'OK': 'OK',

  // Workspace top bar & toasts
  'Import': 'Import',
  'Before': 'Před',
  'Reset': 'Reset',
  'Export': 'Export',
  'Import photos (Ctrl+O)': 'Importovat fotky (Ctrl+O)',
  'Show the original (hold the backslash key)': 'Zobrazit originál (podrž backslash)',
  'Reset every adjustment': 'Vynulovat všechny úpravy',
  'Export at full resolution (Ctrl+E)': 'Exportovat v plném rozlišení (Ctrl+E)',
  'Adjustments reset': 'Úpravy vynulovány',
  'Save preset…': 'Uložit předvolbu…',
  'Save the current look as a reusable preset': 'Uložit aktuální vzhled jako předvolbu',
  'Preset name': 'Název předvolby',
  'My Preset': 'Moje předvolba',
  'Save': 'Uložit',
  'Preset saved to My Presets': 'Předvolba uložena do Mých předvoleb',
  'Preset saved': 'Předvolba uložena',
  'Saved to My Presets': 'Uloženo do Mých předvoleb',
  'Give the preset a name': 'Zadej název předvolby',
  'Name': 'Název',
  'Import complete': 'Import hotov',
  'No photo to export': 'Není žádná fotka k exportu',
  'Workspace': 'Pracovní plocha',
  'Adjust something first to save a preset': 'Nejprve něco uprav, aby se dala uložit předvolba',
  'Zone hidden · tap the eye to restore it': 'Zóna skryta · obnovíš ji kliknutím na oko',
  'Drag the wheel for hue & saturation; use the sliders for fine control.':
      'Táhni kolečkem pro odstín a sytost; přesné doladění je na posuvnících.',

  // Panels / sections
  'Catalog': 'Katalog',
  'Presets': 'Předvolby',
  'Adjust': 'Upravit',
  'Select a photo to adjust': 'Vyberte fotku k úpravě.',
  'Current look': 'Aktuální vzhled',
  'Histogram': 'Histogram',
  'Look': 'Vzhled',
  'Preset': 'Předvolba',
  'Light': 'Světlo',
  'Color': 'Barva',
  'Tone Curve': 'Křivka tónů',
  'Color Mixer': 'Míchání barev',
  'Color Grading': 'Barevné ladění',
  'Effects': 'Efekty',
  'Shadows': 'Stíny',
  'Midtones': 'Střední tóny',
  'Highlights': 'Světla',
  'Global': 'Globálně',
  'Shadows wheel': 'Kolečko stínů',
  'Midtones wheel': 'Kolečko středních tónů',
  'Highlights wheel': 'Kolečko světel',
  'Global wheel': 'Globální kolečko',
  'Hue': 'Odstín',
  'Saturation': 'Sytost',
  'Luminance': 'Jas',
  'Amount': 'Míra',
  'Texture': 'Textura',
  'Clarity': 'Čistota',
  'Dehaze': 'Odstranit opar',
  'Vignette': 'Vinětace',
  'Midpoint': 'Střed',
  'Roundness': 'Zaoblení',
  'Feather': 'Přechod',
  'Grain': 'Zrno',
  'Color mode': 'Režim barvy',
  'B&W': 'Černobílá',
  'Toggle zone': 'Přepnout zónu',
  'Reset zone': 'Resetovat zónu',
  'Vignette style': 'Styl vinětace',
  'Highlight Priority': 'Priorita světel',
  'Color Priority': 'Priorita barev',
  'Paint Overlay': 'Překrytí',
  'My Presets': 'Moje předvolby',
  'Fit': 'Přizpůsobit',
  'Exposure': 'Expozice',
  'Contrast': 'Kontrast',
  'Whites': 'Bílé',
  'Blacks': 'Černé',
  'Temp': 'Teplota',
  'Tint': 'Odstín',
  'Vibrance': 'Živost',
  'Red': 'Červená',
  'Orange': 'Oranžová',
  'Yellow': 'Žlutá',
  'Green': 'Zelená',
  'Aqua': 'Akvamarín',
  'Blue': 'Modrá',
  'Purple': 'Fialová',
  'Magenta': 'Purpurová',
  'Original': 'Originál',
  'Original · no adjustments': 'Originál · bez úprav',
  'Custom look': 'Vlastní vzhled',
  'Non-destructive': 'Nedestruktivní',
  'parameters · non-destructive': 'parametrů · nedestruktivní',
  'No photo selected': 'Není vybraná žádná fotka',
  'RGB composite · input → output': 'RGB složení · vstup → výstup',
  'Double-click to reset': 'Dvojklikem resetuješ',
  '8-channel mixer': '8kanálový mixér',
  'Exports are rendered on this PC at full resolution and filed in My Photos.':
      'Exporty se vykreslují na tomto PC v plném rozlišení a ukládají do Mých fotek.',
  'NO ACCOUNT · NO CLOUD · FREE FOREVER': 'BEZ ÚČTU · BEZ CLOUDU · NAVŽDY ZDARMA',
  'Local render · scroll to zoom · double-click 100%': 'Lokální vykreslení · kolečkem přiblížíš · dvojklik 100 %',
  'No photos yet.\nImport a file to begin.': 'Zatím žádné fotky.\nZačni importem souboru.',
  'Import a photo to start developing': 'Importuj fotku a začni upravovat',
  'BEFORE · ORIGINAL': 'PŘED · ORIGINÁL',
  'AFTER · EDITED': 'PO · UPRAVENÉ',
  'Rendering curve & colour mixer…': 'Vykresluji křivku a míchání barev…',
  'Saved to Photos: ': 'Uloženo do galerie: ',

  // Export dialog
  'Full-resolution render on this PC': 'Vykreslení v plném rozlišení na tomto PC',
  'File name': 'Název souboru',
  'Format': 'Formát',
  'PNG · lossless': 'PNG · bezstrátový',
  'JPEG · camera-ready': 'JPEG · připravený ke sdílení',
  'Quality': 'Kvalita',
  'Size': 'Velikost',
  'Original size': 'Původní velikost',
  'Export photo': 'Exportovat fotku',
  'Exporting…': 'Exportuje se…',
  'Saved': 'Uloženo',
  'Export complete · filed in My Photos': 'Export hotov · uloženo v Mých fotkách',
  'Export failed': 'Export selhal',
  'Enter a file name.': 'Zadej název souboru.',
  'Export again': 'Exportovat znovu',

  // Projects, drafts & preset deletion
  'Save Project': 'Uložit projekt',
  'Save & close': 'Uložit a zavřít',
  'Keep as draft & close': 'Nechat rozpracované a zavřít',
  'Save your project before closing?': 'Uložit rozpracovaný projekt před zavřením?',
  'You have unsaved edits in this project. Save it, export the photo, or close and keep it as a draft on the start screen — you can continue or delete it there whenever you want.':
      'V tomto projektu máš neuložené úpravy. Můžeš ho uložit, exportovat fotku nebo zavřít a nechat ho jako rozpracovaný projekt na úvodní obrazovce — tam v něm můžeš kdykoli pokračovat nebo ho smazat.',
  'If you close without saving or exporting, the project stays on the start screen as a draft so nothing is lost.':
      'Pokud zavřeš bez uložení nebo exportu, projekt ti zůstane na úvodní obrazovce jako rozpracovaný, takže se nic neztratí.',
  'Project saved · find it on the start screen': 'Projekt uložen · najdeš ho na úvodní obrazovce',
  'Project saved': 'Projekt uložen',
  'Adjust something first to save the project': 'Nejprve něco uprav, aby se dal projekt uložit',
  'Delete preset?': 'Smazat předvolbu?',
  'This preset will be removed from My Presets. Photos that use it keep their current look.':
      'Tato předvolba se odstraní z Mých předvoleb. Fotky, které ji používají, si zachovají svůj aktuální vzhled.',
  'Delete preset': 'Smazat předvolbu',
  'Delete': 'Smazat',
  'Preset deleted': 'Předvolba smazána',
  'Delete unfinished project?': 'Smazat rozpracovaný projekt?',
  'Project': 'Projekt',
  'and its edits will be removed from this PC. The original photos stay in My Photos.':
      'a jeho úpravy se odstraní z tohoto PC. Původní fotky zůstanou v Mých fotkách.',
  'Delete project': 'Smazat projekt',
  'Project deleted': 'Projekt smazán',
  'Unfinished projects': 'Rozpracované projekty',
  'Continue where you left off, or delete a project you no longer need':
      'Pokračuj tam, kde jsi skončil, nebo smaž projekt, který už nepotřebuješ',
  'Continue': 'Pokračovat',
  'Scroll drafts left': 'Posunout projekty doleva',
  'Scroll drafts right': 'Posunout projekty doprava',
  'SAVED': 'ULOŽENÉ',
  'DRAFT': 'ROZPRACOVANÉ',
  'edited photo': 'upravená fotka',
  'edited photos': 'upravené fotky',

  // Automatic updates
  'Check for updates…': 'Zkontrolovat aktualizace…',
  'Check for updates': 'Zkontrolovat aktualizace',
  'Zora Studio updates': 'Aktualizace Zora Studio',
  'Installed version': 'Nainstalovaná verze',
  'Automatic updates are available in the installed desktop app.':
      'Automatické aktualizace jsou dostupné v nainstalované desktopové aplikaci.',
  'Check for the latest version on GitHub.': 'Zkontroluj nejnovější verzi na GitHubu.',
  'Checking for updates…': 'Kontroluji aktualizace…',
  'You are up to date': 'Máš nejnovější verzi',
  'New update available': 'Dostupná nová aktualizace',
  'Downloading update…': 'Stahuji aktualizaci…',
  'It downloads in the background. You can keep editing.': 'Stahuje se na pozadí. Můžeš dál upravovat fotky.',
  'Update ready to install': 'Aktualizace je připravena k instalaci',
  'Restart to finish installing': 'Restartuj aplikaci a dokonči instalaci',
  'Your presets, drafts and settings stay untouched.': 'Tvé předvolby, rozpracované projekty a nastavení zůstanou zachovány.',
  'The update installs automatically when you quit.': 'Aktualizace se nainstaluje automaticky při ukončení aplikace.',
  'Restart & install': 'Restartovat a nainstalovat',
  'Later': 'Později',
  'Hide': 'Skrýt',
  'Check again': 'Zkontrolovat znovu',
  'Update check failed': 'Kontrola aktualizací selhala',
  'Check your internet connection and try again.': 'Zkontroluj připojení k internetu a zkus to znovu.',
  'What\'s new': 'Co je nového',
  'What\'s new in Zora Studio': 'Co je nového v Zora Studio',
  'Install now': 'Nainstalovat teď',
  'Installing as soon as the download finishes.': 'Nainstaluje se hned po stažení.',
  'It downloads in the background. Zora Studio restarts to finish installing.':
      'Stahuje se na pozadí. Zora Studio se restartuje a dokončí instalaci.',
  'Bug fixes, performance improvements and new features.':
      'Opravy chyb, rychlejší fungování a nové funkce.',
  'No published update was found yet. You are running the newest available version.':
      'Zatím není zveřejněná žádná aktualizace. Máš nejnovější dostupnou verzi.',
  'Couldn\'t reach GitHub. Check your internet connection and try again.':
      'Nepodařilo se spojit s GitHubem. Zkontroluj připojení k internetu a zkus to znovu.',
  'The update could not be downloaded. Check your internet connection and try again.':
      'Aktualizaci se nepodařilo stáhnout. Zkontroluj připojení k internetu a zkus to znovu.',
  'Couldn\'t check for updates right now. Please try again later.':
      'Teď se nepodařilo zkontrolovat aktualizace. Zkus to prosím později.',
  'Download APK': 'Stáhnout APK',
  'Download in your browser, then confirm installation on your device. Your presets, drafts and photos stay untouched.':
      'Stáhne se v prohlížeči, instalaci potvrdíš na zařízení. Tvé předvolby, rozpracované projekty a fotky zůstanou zachovány.',
  'Couldn\'t open the browser. Open the GitHub release page and download the APK manually.':
      'Nepodařilo se otevřít prohlížeč. Otevři stránku vydání na GitHubu a stáhni APK ručně.',

  // Masking (local adjustments)
  'Masking': 'Maskování',
  'Done': 'Hotovo',
  'Linear': 'Lineární',
  'Radial': 'Kruhová',
  'Brush': 'Štětec',
  'Gradient': 'Přechod',
  'Paint': 'Malování',
  'Invert': 'Obrátit',
  'Opacity': 'Krytí',
  'Local adjustments': 'Lokální úpravy',
  'Hide mask': 'Skrýt masku',
  'Show mask': 'Zobrazit masku',
  'Delete mask': 'Smazat masku',
  'Mask limit reached · 16 masks per photo': 'Dosažen limit masek · 16 masek na fotku',
  'Local adjustments: brighten a sky, darken the background or paint light only where you want it.':
      'Lokální úpravy: prosvětli oblohu, ztmav pozadí nebo namaluj světlo jen tam, kde ho chceš.',
  'Pick a tool, then drag or paint on the photo.': 'Vyber nástroj a pak táhni nebo maluj přímo na fotce.',
  'Drag on the photo: from where the effect starts to where it is strongest.':
      'Táhni po fotce: od místa, kde efekt začíná, po místo, kde je nejsilnější.',
  'Drag on the photo from the centre outwards to set the size.':
      'Táhni po fotce od středu směrem ven a nastav velikost.',
  'Paint on the photo. Each stroke becomes its own mask.':
      'Maluj po fotce. Každý tah se uloží jako samostatná maska.',
  'Drag the pins on the photo to move or resize this mask.':
      'Táhni za body na fotce a masku tak posuneš nebo změníš její velikost.',
  'No masks yet. Linear, Radial and Brush appear here once placed.':
      'Zatím žádné masky. Lineární, Kruhová a Štětec se tu objeví po umístění.',

  // RAW files
  'Open camera RAW files too (CR2, CR3, NEF, ARW, DNG, RAF…).':
      'Otevírej i RAW soubory z fotoaparátu (CR2, CR3, NEF, ARW, DNG, RAF…).',
  'Masking in the right panel brightens a sky or paints local light.':
      'Maskování v pravém panelu prosvětlí oblohu nebo namaluje lokální světlo.',
  'JPEG, PNG, WebP and camera RAW (CR2, CR3, NEF, ARW, DNG, RAF…) are supported. Pick photos from your gallery, or use RAW / DNG… to browse RAW files on Android. RAW files open from the preview inside the file.':
      'Podporované jsou JPEG, PNG, WebP a fotoaparátové RAW (CR2, CR3, NEF, ARW, DNG, RAF…). Fotky vybereš z galerie nebo pro RAW soubory použij tlačítko RAW / DNG… (Android). RAW se otevírá z náhledu uloženého přímo v souboru.',
  'RAW / DNG…': 'RAW / DNG…',
  'RAW files are opened from the preview stored inside the file — no template or preset is needed. If a RAW has no preview, choose another photo.':
      'RAW se otevírá z náhledu uloženého přímo v souboru — nepotřebuješ žádnou šablonu ani předvolbu. Pokud RAW náhled nemá, vyber jinou fotku.',
  'RAW file · edited from the embedded camera preview':
      'RAW soubor · upravováno z vloženého náhledu fotoaparátu',
  'This RAW has no embedded preview': 'Tento RAW nemá vložený náhled',
  'RAW without preview skipped': 'RAW bez náhledu přeskočen',
  'PRESET': 'PŘEDVOLBA',
  'LOOK': 'VZHLED',

  // Photo deletion & new-project options
  'Open': 'Otevřít',
  'Delete photo…': 'Smazat fotku…',
  'Hide sample…': 'Skrýt ukázku…',
  'Delete photo?': 'Smazat fotku?',
  'Hide sample photo?': 'Skrýt ukázkovou fotku?',
  'This photo will be removed from My Photos on this PC. Original files are not affected.':
      'Tato fotka se odstraní z Mých fotek na tomto PC. Původní soubory zůstanou nedotčeny.',
  'This bundled sample will be hidden from the start screen and catalog. You can restore hidden samples in Settings.':
      'Tato ukázková fotka se skryje z úvodní obrazovky a katalogu. Skryté ukázky můžeš obnovit v Nastavení.',
  'Photo deleted': 'Fotka smazána',
  'Sample hidden': 'Ukázka skryta',
  'Restore sample photos': 'Obnovit ukázkové fotky',
  'In this project': 'V tomto projektu',
  'Show sample photos': 'Zobrazit ukázkové fotky',
  'Bundled examples appear in the catalog.': 'Ukázky se zobrazí v katalogu.',
  'Show built-in presets': 'Zobrazit vestavěné předvolby',
  'Ready-made looks appear together with My Presets.':
      'Hotové vzhledy se zobrazí spolu s Mými předvolbami.',
  'My Photos and My Presets are always shown.':
      'Moje fotky a Moje předvolby se zobrazují vždy.',
  'Built-in presets are hidden in this project.': 'Vestavěné předvolby jsou v tomto projektu skryté.',

  // Crop & Straighten + History + Detail
  'Crop & Straighten': 'Oříznutí a narovnání',
  'Crop': 'Oříznout',
  'Rotate 90°': 'Otočit o 90°',
  'Aspect': 'Poměr stran',
  'Free': 'Volný',
  'Straighten': 'Narovnat',
  'Non-destructive crop and straighten. Exports use the cropped frame.':
      'Nedestruktivní oříznutí a narovnání. Export použije oříznutý rám.',
  'Drag inside the frame to move; drag corners or edges to resize.':
      'Táhni uvnitř rámečku pro přesun; táhni rohy nebo okraje pro změnu velikosti.',
  'History': 'Historie',
  'Undo': 'Zpět',
  'Redo': 'Vpřed',
  'No history yet': 'Zatím žádná historie',
  'Press Ctrl+Z to undo and Ctrl+Y to redo. Steps are kept while this project is open.':
      'Ctrl+Z vrátí krok zpět a Ctrl+Y ho obnoví. Kroky zůstávají, dokud je projekt otevřený.',
  'Undo (Ctrl+Z)': 'Zpět (Ctrl+Z)',
  'Redo (Ctrl+Y)': 'Vpřed (Ctrl+Y)',
  'Opened state': 'Po otevření',
  'Adjustments': 'Úpravy',
  'Preset amount': 'Síla předvolby',
  'Reset all': 'Vynulovat vše',
  'Copy adjustments': 'Kopírovat úpravy',
  'Paste adjustments': 'Vložit úpravy',
  'Adjustments copied': 'Úpravy zkopírovány',
  'Adjustments pasted': 'Úpravy vloženy',
  'Detail': 'Detaily',
  'Sharpening': 'Doostření',
  'Noise Reduction': 'Potlačení šumu',
  'Color Noise Reduction': 'Potlačení barevného šumu',
  // Spot heal, compare, ratings & batch
  'Spot Heal': 'Retuš bodů',
  'Heal': 'Retušovat',
  'Spots': 'Body',
  'Heal size': 'Velikost retuše',
  'Heal strength': 'Síla retuše',
  'Spot limit reached': 'Dosažen limit bodů',
  'Click the photo to heal a blemish. Right-click a spot to remove it.':
      'Kliknutím na fotku odstraníte skvrnu. Pravým kliknutím na bod ho odstraníte.',
  'Each dab borrows colour from the ring around it. Size and strength apply to the next dab; Undo removes dabs one by one.':
      'Každý bod převezme barvu z prstence kolem sebe. Velikost a síla platí pro další bod; Zpět odstraňuje body po jednom.',
  'Compare': 'Porovnat',
  'Compare before and after (C)': 'Porovnat před a po (C)',
  'BEFORE': 'PŘED',
  'AFTER': 'PO',
  'Rate': 'Hodnotit',
  'Pick': 'Vybraná',
  'Reject': 'Zamítnout',
  'Batch': 'Dávka',
  'Batch export': 'Dávkový export',
  'Batch export…': 'Dávkový export…',
  'Batch Export…': 'Dávkový export…',
  'Ctrl+click photos in the catalog to select them for syncing or batch export.':
      'Ctrl+kliknutím vyberte fotky v katalogu pro synchronizaci nebo dávkový export.',
  'Select for batch (Ctrl+click)': 'Vybrat do dávky (Ctrl+kliknutí)',
  'Select for batch': 'Vybrat do dávky',
  'Remove from batch': 'Odebrat z dávky',
  '1 photo selected': 'Vybrána 1 fotka',
  'photos selected': 'vybrané fotky',
  'Sync to selected': 'Přenést na vybrané',
  'Select all': 'Vybrat vše',
  'Clear': 'Vyčistit',
  'Batch export uses the': 'Dávkový export použije',
  'when nothing is selected.': 'když nic není vybráno.',
  "Sync copies this photo's look to the selected photos and keeps each photo's own crop.":
      'Synchronizace přenese vzhled této fotky na vybrané fotky a každá fotka si ponechá svůj vlastní ořez.',
  'Select photos with Ctrl+click to sync': 'Vyberte fotky s Ctrl+kliknutím pro synchronizaci',
  'Adjust the current photo first': 'Nejprve upravte aktuální fotku',
  'Synced look to': 'Vzhled přenesen na',
  'Synced look': 'Přenesený vzhled',
  'Nothing to export yet': 'Zatím není co exportovat',
  'Output size': 'Velikost výstupu',
  'photo': 'fotka',
  'photos': 'fotky',
  'rendered offline on this PC': 'vykresleno offline na tomto PC',
  'Output size follows each photo and its crop.': 'Velikost výstupu se řídí každou fotkou a jejím ořezem.',
  'First photo': 'První fotka',
  'Destination': 'Cíl',
  'Ask where to save each file': 'Zeptat se, kam uložit každý soubor',
  'Choose folder…': 'Vybrat složku…',
  'Pick a folder once and every photo lands there, or leave it empty to choose a location per photo.':
      'Vyberte složku jednou a všechny fotky skončí tam, nebo ji nechte prázdnou a místo vyberte pro každou fotku.',
  'No folder chosen — each photo will ask where to save.':
      'Žádná složka nebyla vybrána — každá fotka se zeptá, kam ji uložit.',
  'Each finished file was sent to its own save dialog.':
      'Každý hotový soubor se odeslal do vlastního dialogu pro uložení.',
  'Saved to': 'Uloženo do',
  'Saved to your gallery in the Zora album.': 'Uloženo do galerie v albu Zora.',
  'Gallery · Zora album': 'Galerie · album Zora',
  'Every finished photo is saved to your gallery in the Zora album.':
      'Každá hotová fotka se uloží do galerie v albu Zora.',
  'Exported': 'Exportováno',
  'Failed': 'Selhalo',
  'Exporting': 'Exportuje se',
  // Batch export folder checkbox
  'Create a "Zora Export" folder': 'Vytvořit složku Zora Export',
  'Choose a destination folder first to create the export folder.':
      'Pokud chcete vytvořit složku pro export, nejprve vyberte cílovou složku.',
  // Crop zoom, rotate buttons & tone-curve tools
  'Zoom': 'Přiblížení',
  'Rotate 90° left': 'Otočit o 90° vlevo',
  'Rotate 90° right': 'Otočit o 90° vpravo',
  'Scroll to zoom over the photo; drag outside the frame (or with the right mouse button) to pan.':
      'Kolečkem myši přiblížíte fotografii; posunete ji tažením mimo rámu (nebo pravým tlačítkem myši).',
  'Luma': 'Jas',
  'Curve presets': 'Předvolby křivky',
  'S-Curve': 'S-křivka',
  'Soft': 'Jemná',
  'Punch': 'Kontrast',
  'Matte': 'Matná',
  'Lift': 'Zesvětlit',
  'Darken': 'Ztmavit',
  'Click the grid to add a point and drag it to shape the curve. Double-click a point to reset it to the diagonal, right-click a point to remove it.':
      'Kliknutím do mřížky přidáte bod a tažením jej upravíte křivku. Dvojklikem na bod jej vrátíte na diagonálu, pravým kliknutím na bod jej odstraníte.',
  // Live Photo timeline & motion export
  'Pause': 'Pauza',
  'Play': 'Přehrát',
  'Scrub': 'Posun časem',
  'Frame': 'Snímek',
  'Cover': 'Titulka',
  'Trimmed': 'Vystřižená',
  'Included': 'Zahrnutá',
  'Set cover': 'Nastavit titulku',
  'Move left': 'Posunout vlevo',
  'Move right': 'Posunout vpravo',
  'Frame duration': 'Trvání snímku',
  'frames included': 'snímků zahrnutých',
  'Trim, reorder and set how long each frame plays. Export → GIF saves the edited motion.':
      'Ořež, přeskládej a nastav, jak dlouho se každá snímka přehrává. Export → GIF uloží upravený pohyb.',
  'Still image': 'Statická fotka',
  'Live Photo timeline': 'Časová osa Live Photo',
  'This photo has no Live Photo motion timeline.':
      'Tato fotka nemá časovou osu pohybu Live Photo.',
  'GIF · live motion': 'GIF · živý pohyb',
  'Live': 'Live',
  'Choose from My Photos': 'Vybrat z Moje fotky',
  'Photo': 'Fotka',
  'Capture Live Photo': 'Nasnímat Live Photo',
  'Recording Live Photo…': 'Nahrávám Live Photo…',
  'Live Photo capture is not available right now':
      'Nahrávání Live Photo teď není dostupné',
  'No photos in My Photos yet. Import or capture one first.':
      'V Moje fotky ještě nejsou žádné fotky. Nejprve jednu naimportuj nebo nafoť.',
  'Show the motion timeline for live photos in the editor.':
      'Zobrazit časovou osu pohybu pro live fotky v editoru.',
  // In-app camera (photo + Live Photo viewfinder)
  'Camera': 'Fotoaparát',
  'Camera…': 'Fotoaparát…',
  'Flip camera': 'Otočit fotoaparát',
  'Flash off': 'Blesk vypnutý',
  'Flash auto': 'Blesk automaticky',
  'Flash on': 'Blesk zapnutý',
  'Close camera': 'Zavřít fotoaparát',
  'Single still photo': 'Jedna statická fotka',
  'Live Photo · short motion burst': 'Live Photo · krátký pohybový záběr',
  'Camera is starting…': 'Spouštím fotoaparát…',
  'Taking photo…': 'Fotím…',
  'Capture failed. Please try again.': 'Snímání selhalo. Zkus to znovu.',
  'Try again': 'Zkusit znovu',
  'Retake': 'Znovu nasnímat',
  'Use photo': 'Použít fotku',
  'Take photo': 'Vyfotit',
  'frames': 'snímky',
  'Camera unavailable': 'Fotoaparát není dostupný',
  'Camera permission is required. Allow camera access in Settings and try again.':
      'Fotoaparát potřebuje povolení. Povol přístup ke kameře v Nastavení a zkus to znovu.',
  'No camera was found on this device.': 'V tomto zařízení nebyl nalezen žádný fotoaparát.',
  'Camera is not available on this device.': 'Fotoaparát není v tomto zařízení dostupný.',
  'Take photo with the in-app camera': 'Vyfotit fotoaparátem v aplikaci',
  'Photo saved to My Photos': 'Fotka uložena do Moje fotky',
  'Live Photo saved to My Photos': 'Live Photo uložena do Moje fotky',
};
