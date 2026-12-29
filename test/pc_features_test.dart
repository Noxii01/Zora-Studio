import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/editing/tone_adjustments.dart';
import 'package:fotografia/core/editing/tone_processor.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/raw_decoder.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_batch_dialog.dart';
import 'package:fotografia/features/pc/pc_color_wheel.dart';
import 'package:fotografia/features/pc/pc_desktop_bridge.dart';
import 'package:fotografia/features/pc/pc_menu.dart';
import 'package:fotografia/features/pc/pc_models.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_shell.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_updates.dart';
import 'package:fotografia/features/pc/pc_widgets.dart';
import 'package:fotografia/features/pc/pc_workspace.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStore.init();
    await SamplePhotos.preload();
    await PhotoLibrary.instance.ensureLoaded();
    await PcSettings.instance.load();
  });

  setUp(() async {
    await PcSettings.instance.setLanguage('en');
    await PcSettings.instance.setShowStartOnLaunch(true);
    await PcSettings.instance.setShowSamples(true);
    await PcSettings.instance.setShowBuiltInPresets(true);
    await PcSettings.instance.restoreSamples();
    await LocalStore.setJsonList(LocalStore.kCustomPresets, []);
    await PhotoLibrary.instance.clear();
    await PcProjectStore.clear();
    PcUpdates.instance.debugReset();
    PcDesktopBridge.instance.debugReset();
  });

  tearDown(() {
    PcUpdates.instance.debugReset();
    PcDesktopBridge.instance.debugReset();
  });

  Future<void> settleTimers(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> pumpWorkspace(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 120));
  }

  img.Image uniform(int w, int h, int r, int g, int b) {
    final im = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        im.setPixelRgb(x, y, r, g, b);
      }
    }
    return im;
  }

  int pxR(img.Image im, int x, int y) => im.getPixel(x, y).r.round();
  int pxG(img.Image im, int x, int y) => im.getPixel(x, y).g.round();
  int pxB(img.Image im, int x, int y) => im.getPixel(x, y).b.round();

  group('tone adjustments model', () {
    test('grading, effects and vignette shape round-trip through JSON', () {
      final grading = List<double>.filled(12, 0);
      grading[0] = 320; // shadows hue
      grading[1] = 24; // shadows saturation
      grading[2] = -10; // shadows luminance
      grading[6] = 45; // highlights hue
      grading[7] = 35; // highlights saturation
      grading[8] = 12;
      final adj = ToneAdjustments(
        texture: 18,
        clarity: -12,
        dehaze: 22,
        vignette: -35,
        vignetteMidpoint: 68,
        vignetteRoundness: 42,
        vignetteFeather: 24,
        vignetteHighlights: 55,
        vignetteStyle: 2,
        gradingBw: true,
        grading: grading,
      );
      final back = ToneAdjustments.fromJson(adj.toJson());
      expect(back.texture, 18);
      expect(back.clarity, -12);
      expect(back.dehaze, 22);
      expect(back.vignette, -35);
      expect(back.vignetteMidpoint, 68);
      expect(back.vignetteRoundness, 42);
      expect(back.vignetteFeather, 24);
      expect(back.vignetteHighlights, 55);
      expect(back.vignetteStyle, 2);
      expect(back.gradingBw, isTrue);
      expect(back.grading, grading);
      expect(back.isIdentity, isFalse);
    });

    test('hue-only grading is ignored, saturation or luminance counts as an edit', () {
      final hueOnly = List<double>.filled(12, 0)..[6] = 210;
      expect(ToneAdjustments(grading: hueOnly).hasGrading, isFalse);
      expect(ToneAdjustments(grading: hueOnly).isIdentity, isTrue);
      final sat = List<double>.filled(12, 0)..[7] = 10;
      expect(ToneAdjustments(grading: sat).hasGrading, isTrue);
      expect(ToneAdjustments(grading: sat).isIdentity, isFalse);
      final lum = List<double>.filled(12, 0)..[8] = -15;
      expect(ToneAdjustments(grading: lum).hasGrading, isTrue);
      expect(ToneAdjustments(grading: lum).isIdentity, isFalse);
      expect(const ToneAdjustments(gradingBw: true).hasGrading, isTrue);
      expect(const ToneAdjustments(gradingBw: true).isIdentity, isFalse);
    });

    test('pixel effects flag includes new local effects, grading and vignette shape', () {
      expect(const ToneAdjustments(texture: 5).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(dehaze: -5).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(vignette: -20).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(vignetteRoundness: 30).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(vignetteFeather: 20).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(vignette: 20).hasPixelEffects, isTrue);
      expect(const ToneAdjustments(vignetteStyle: 1).hasPixelEffects, isFalse);
      expect(const ToneAdjustments(grain: 30).hasPixelEffects, isFalse);
    });
  });

  group('renderToneImage new effects', () {
    test('colour grading tints the global zone and B&W mode neutralises colour', () {
      final grey = uniform(8, 8, 128, 128, 128);
      final grading = List<double>.filled(12, 0);
      grading[9] = 0; // global hue red
      grading[10] = 100; // global saturation full
      final tinted = renderToneImage(grey, ToneAdjustments(grading: grading));
      expect(pxR(tinted, 4, 4), greaterThan(pxG(tinted, 4, 4) + 25));
      expect(pxR(tinted, 4, 4), greaterThan(pxB(tinted, 4, 4) + 25));

      final colourful = uniform(8, 8, 200, 80, 40);
      final bw = renderToneImage(colourful, const ToneAdjustments(gradingBw: true));
      expect(pxR(bw, 4, 4), pxG(bw, 4, 4));
      expect(pxG(bw, 4, 4), pxB(bw, 4, 4));
    });

    test('texture, clarity and dehaze change pixels on a detailed image', () {
      final src = img.Image(width: 24, height: 24);
      for (var y = 0; y < 24; y++) {
        for (var x = 0; x < 24; x++) {
          final v = ((x ~/ 2 + y ~/ 2).isEven) ? 70 : 200;
          src.setPixelRgb(x, y, v, v, v);
        }
      }
      final base = renderToneImage(src, const ToneAdjustments(contrast: 0, texture: 0));
      final tex = renderToneImage(src, const ToneAdjustments(texture: 80));
      final cla = renderToneImage(src, const ToneAdjustments(clarity: 80));
      var texDiff = 0;
      var claDiff = 0;
      for (var y = 2; y < 22; y++) {
        for (var x = 2; x < 22; x++) {
          texDiff += (pxR(tex, x, y) - pxR(base, x, y)).abs();
          claDiff += (pxR(cla, x, y) - pxR(base, x, y)).abs();
        }
      }
      expect(texDiff, greaterThan(0));
      expect(claDiff, greaterThan(0));

      final flat = uniform(12, 12, 100, 100, 100);
      final dehazed = renderToneImage(flat, const ToneAdjustments(dehaze: 100));
      expect(pxR(dehazed, 6, 6), lessThan(100));
    });

    test('vignette respects amount sign, midpoint, roundness, feather, highlights and style', () {
      final grey = uniform(64, 64, 130, 130, 130);
      final dark = renderToneImage(grey, const ToneAdjustments(vignette: 80));
      expect(pxR(dark, 32, 32), closeTo(130, 1));
      expect(pxR(dark, 1, 1), lessThan(pxR(dark, 32, 32) - 10));

      final bright = renderToneImage(grey, const ToneAdjustments(vignette: -80));
      expect(pxR(bright, 1, 1), greaterThan(pxR(bright, 32, 32) + 10));

      // Wider feather keeps more of the mid-frame untouched.
      final hard = renderToneImage(grey, const ToneAdjustments(vignette: 80, vignetteFeather: 5));
      final soft = renderToneImage(
          grey, const ToneAdjustments(vignette: 80, vignetteFeather: 95));
      expect(pxR(hard, 16, 16), lessThan(pxR(soft, 16, 16)));

      // Roundness blends the radial falloff towards a square shape, which
      // changes the falloff between the edge and the corner.
      final square = renderToneImage(
          grey, const ToneAdjustments(vignette: 80, vignetteRoundness: 100));
      final radial = renderToneImage(grey, const ToneAdjustments(vignette: 80));
      expect(pxR(square, 57, 57), isNot(pxR(radial, 57, 57)));

      // Paint Overlay negative brightens corners toward white.
      final paint = renderToneImage(
          grey,
          const ToneAdjustments(
              vignette: -70, vignetteStyle: 2, vignetteRoundness: 100));
      expect(pxR(paint, 1, 1), greaterThan(130));
    });
  });

  test('runFullDeepPipeline bakes the complete look while runDeepPipeline stays curve/HSL only', () async {
    final src = uniform(48, 48, 120, 120, 120);
    final jpeg = Uint8List.fromList(img.encodeJpg(src, quality: 95));

    // Legacy mobile pipeline returns null when only local effects are active.
    expect(await runDeepPipeline(jpeg, const ToneAdjustments(vignette: 80)), isNull);
    expect(await runDeepPipeline(jpeg, const ToneAdjustments(texture: 50)), isNull);

    final full = await runFullDeepPipeline(
        jpeg, const ToneAdjustments(exposure: 1.0, vignette: 80), maxDim: 64);
    expect(full, isNotNull);
    final im = img.decodeJpg(full!)!;
    final center = pxR(im, im.width ~/ 2, im.height ~/ 2);
    final corner = pxR(im, 1, 1);
    expect(center, greaterThan(150)); // +1 EV brightening baked in
    expect(corner, lessThan(center - 20)); // vignette baked in
    expect(await runFullDeepPipeline(jpeg, const ToneAdjustments(grain: 40), maxDim: 64), isNull);
  });

  test('renderTonePreviewFrame caches preview-sized bases and returns baked RGBA pixels', () {
    clearTonePreviewCache();
    addTearDown(clearTonePreviewCache);
    final jpeg = Uint8List.fromList(img.encodeJpg(uniform(1200, 800, 130, 130, 130), quality: 92));
    const adj = ToneAdjustments(exposure: 0.6, vignette: 80);

    final fast = renderTonePreviewFrame(jpeg, adj, maxDim: 240);
    expect(fast, isNotNull);
    expect(fast!.width, 240);
    expect(fast.height, 160);
    expect(fast.rgba.length, 240 * 160 * 4);
    expect(fast.rgba[3], 255); // opaque alpha
    final center = fast.rgba[(80 * 240 + 120) * 4];
    final corner = fast.rgba[0];
    expect(center, greaterThan(150)); // +0.6 EV baked in
    expect(corner, lessThan(center - 20)); // vignette baked in

    // Repeated frames at the same size reuse the cached base byte-for-byte.
    final again = renderTonePreviewFrame(jpeg, adj, maxDim: 240);
    expect(again!.rgba, fast.rgba);

    // A larger settled size is derived from the cached source, not re-decoded.
    final full = renderTonePreviewFrame(jpeg, adj, maxDim: 480);
    expect(full, isNotNull);
    expect(full!.width, 480);
    expect(full.height, 320);
    expect(full.rgba.length, 480 * 320 * 4);

    // Masks and full effects run through the same CPU preview path.
    const masked = ToneAdjustments(
      masks: [
        MaskLayer(
          id: 'm1',
          name: 'Linear 1',
          kind: MaskKind.linear,
          points: [Offset(0.5, 0.0), Offset(0.5, 0.5)],
          adjust: MaskAdjust(exposure: 1.0),
        ),
      ],
    );
    final withMask = renderTonePreviewFrame(jpeg, masked, maxDim: 240);
    expect(withMask, isNotNull);
    expect(withMask!.rgba, isNot(fast.rgba));
  });

  test('preview geometry cache reuses crop/rotate frames and matches cold renders', () {
    clearTonePreviewCache();
    addTearDown(clearTonePreviewCache);
    final src = img.Image(width: 160, height: 100);
    for (var y = 0; y < 100; y++) {
      for (var x = 0; x < 160; x++) {
        src.setPixelRgb(x, y, (x * 255 ~/ 160), (y * 255 ~/ 100), ((x + y) * 3) % 256);
      }
    }
    final jpeg = Uint8List.fromList(img.encodeJpg(src, quality: 95));
    const geo = ToneAdjustments(
      cropX: 0.1,
      cropY: 0.1,
      cropW: 0.6,
      cropH: 0.6,
      quarterTurns: 1,
      straighten: 1.5,
    );
    const graded = ToneAdjustments(
      cropX: 0.1,
      cropY: 0.1,
      cropW: 0.6,
      cropH: 0.6,
      quarterTurns: 1,
      straighten: 1.5,
      exposure: 0.6,
      contrast: 15,
      curve: [Offset(0, 0), Offset(0.25, 0.18), Offset(0.75, 0.84), Offset(1, 1)],
    );

    // Rotated base 100x160, then 60% crop -> 60x96.
    final geoA = renderGeometryPreviewFrame(jpeg, geo, maxDim: 160);
    expect(geoA, isNotNull);
    expect(geoA!.width, 60);
    expect(geoA.height, 96);
    // Tone settings never change the geometry texture (cache hit).
    final geoToned = renderGeometryPreviewFrame(jpeg, geo.copyWith(exposure: 1.0, curve: graded.curve), maxDim: 160);
    expect(geoToned!.rgba, geoA.rgba);
    // Geometry-only preview equals the full preview with identity tone.
    final plain = renderTonePreviewFrame(jpeg, geo, maxDim: 160);
    expect(plain!.rgba, geoA.rgba);

    // A graded frame rendered on the warm geometry cache matches a cold render
    // byte-for-byte, and changing tone keeps the same cropped dimensions.
    final warm = renderTonePreviewFrame(jpeg, graded, maxDim: 160)!;
    expect(warm.width, 60);
    expect(warm.height, 96);
    final warm2 = renderTonePreviewFrame(jpeg, graded.copyWith(exposure: 0.9), maxDim: 160)!;
    expect(warm2.width, 60);
    expect(warm2.height, 96);
    clearTonePreviewCache();
    final cold = renderTonePreviewFrame(jpeg, graded, maxDim: 160)!;
    expect(warm.rgba, cold.rgba);
  });

  group('Zora Studio shell & start screen', () {
    Future<void> pumpShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 150));
    }

    testWidgets('start screen shows welcome, samples, menus and opens the workspace', (tester) async {
      await pumpShell(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Welcome to Zora Studio'), findsOneWidget);
      expect(find.text('Recent photos'), findsOneWidget);
      expect(find.text('File'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('New Project'), findsOneWidget);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);

      // Tap a sample card to enter the develop workspace directly.
      await tester.tap(find.text('Golden Hour Lake.jpg').last);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('CATALOG'), findsOneWidget);
      expect(find.text('HISTOGRAM'), findsOneWidget);
      expect(find.text('File'), findsOneWidget);

      // File → Start Screen returns to the welcome page.
      await tester.tap(find.text('File'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Start Screen'), findsOneWidget);
      await tester.tap(find.text('Start Screen'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Welcome to Zora Studio'), findsOneWidget);
      await settleTimers(tester);
    });

    testWidgets('language switch from Settings menu updates both screens', (tester) async {
      await pumpShell(tester);
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Slovenčina'), findsWidgets);
      await tester.tap(find.text('Slovenčina').last);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Vitaj v Zora Studio'), findsOneWidget);
      expect(find.text('Súbor'), findsOneWidget);
      expect(find.text('Nastavenia'), findsOneWidget);
      final stored = LocalStore.getJsonMap(PcSettings.storeKey);
      expect(stored?['language'], 'sk');
      expect(pcT('Save Preset'), 'Uložiť predvoľbu');
      await PcSettings.instance.setLanguage('en');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Welcome to Zora Studio'), findsOneWidget);
      await settleTimers(tester);
    });

    testWidgets('Czech language in Settings menu and start screen chips is remembered', (tester) async {
      await pumpShell(tester);
      // The start screen offers all three languages as chips.
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Slovenčina'), findsOneWidget);
      expect(find.text('Čeština'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.text('Čeština').last);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Vítejte v Zora Studio'), findsOneWidget);
      expect(find.text('Soubor'), findsOneWidget);
      expect(find.text('Nastavení'), findsOneWidget);
      expect(find.text('RYCHLÝ START'), findsOneWidget);
      final stored = LocalStore.getJsonMap(PcSettings.storeKey);
      expect(stored?['language'], 'cs');
      expect(pcT('Save Preset'), 'Uložit předvolbu');
      expect(pcT('Masking'), 'Maskování');
      await PcSettings.instance.setLanguage('en');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Welcome to Zora Studio'), findsOneWidget);
      await settleTimers(tester);
    });

    Future<void> rightClick(WidgetTester tester, Finder finder) async {
      await tester.tap(finder, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
    }

    Future<void> openDeleteDialog(WidgetTester tester, String entry) async {
      await tester.tap(find.text(entry));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 150));
    }

    testWidgets('right-clicking a photo in the main menu deletes it from My Photos', (tester) async {
      final jpeg = Uint8List.fromList(img.encodeJpg(uniform(120, 120, 120, 80, 40)));
      final lib = await tester.runAsync(
        () => PhotoLibrary.instance.addBytes(jpeg, name: 'My Photo.jpg', kind: 'import'),
      );
      expect(lib, isNotNull);
      await pumpShell(tester);
      expect(find.text('My Photo.jpg'), findsOneWidget);

      // Context menu offers Open + Delete; Cancel keeps the photo.
      await rightClick(tester, find.text('My Photo.jpg'));
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Delete photo…'), findsOneWidget);
      await openDeleteDialog(tester, 'Delete photo…');
      expect(find.text('Delete photo?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(PhotoLibrary.instance.items.any((e) => e.id == lib!.id), isTrue);
      expect(find.text('My Photo.jpg'), findsOneWidget);

      // Confirming deletes it from the library and the start screen.
      await rightClick(tester, find.text('My Photo.jpg'));
      await openDeleteDialog(tester, 'Delete photo…');
      expect(find.text('Delete photo?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(PhotoLibrary.instance.items.any((e) => e.id == lib!.id), isFalse);
      expect(find.text('My Photo.jpg'), findsNothing);
      expect(find.textContaining('Photo deleted'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('right-clicking a sample hides it and Settings restores sample photos', (tester) async {
      await pumpShell(tester);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);

      await rightClick(tester, find.text('Golden Hour Lake.jpg').last);
      expect(find.text('Hide sample…'), findsOneWidget);
      await openDeleteDialog(tester, 'Hide sample…');
      expect(find.text('Hide sample photo?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(PcSettings.instance.hiddenSamples, contains('sample-0'));
      expect(LocalStore.getJsonMap(PcSettings.storeKey)?['hiddenSamples'], contains('sample-0'));
      expect(find.text('Golden Hour Lake.jpg'), findsNothing);
      expect(find.textContaining('Sample hidden'), findsOneWidget);

      // Settings exposes "Restore sample photos" only while samples are hidden.
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Restore sample photos'), findsOneWidget);
      await tester.tap(find.text('Restore sample photos'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(PcSettings.instance.hiddenSamples, isEmpty);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('new project dialog offers sample and built-in preset switches and remembers them', (tester) async {
      await pumpShell(tester);
      await tester.tap(find.text('New Project'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('New project'), findsOneWidget);
      expect(find.text('Show sample photos'), findsOneWidget);
      expect(find.text('Show built-in presets'), findsOneWidget);
      expect(find.text('Bundled examples appear in the catalog.'), findsOneWidget);
      expect(find.text('Ready-made looks appear together with My Presets.'), findsOneWidget);
      expect(find.text('My Photos and My Presets are always shown.'), findsOneWidget);
      expect(PcSettings.instance.showSamples, isTrue);
      expect(PcSettings.instance.showBuiltInPresets, isTrue);

      await tester.tap(find.text('Show sample photos'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('Show built-in presets'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(PcSettings.instance.showSamples, isFalse);
      expect(PcSettings.instance.showBuiltInPresets, isFalse);
      final stored = LocalStore.getJsonMap(PcSettings.storeKey);
      expect(stored?['showSamples'], isFalse);
      expect(stored?['showBuiltInPresets'], isFalse);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 300));
      await settleTimers(tester);
    });
  });

  group('workspace colour grading, effects and save preset', () {
    testWidgets('colour grading wheel, zone eye toggle and reset arrow update the look', (tester) async {
      await pumpWorkspace(tester);
      await tester.tap(find.text('COLOR GRADING'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PcColorWheel), findsOneWidget);
      expect(find.text('SHADOWS'), findsOneWidget);
      expect(find.text('MIDTONES'), findsOneWidget);
      expect(find.text('GLOBAL'), findsOneWidget);

      // Drag the Highlights wheel from its centre towards saturated orange/red.
      final wheel = find.byType(PcColorWheel);
      await tester.ensureVisible(wheel);
      await tester.pump(const Duration(milliseconds: 150));
      final center = tester.getCenter(wheel);
      await tester.dragFrom(center, const Offset(46, -18));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Custom look'), findsWidgets);
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      expect(find.text('Color Grading · non-destructive'), findsWidgets);

      // Eye hides the active zone (zeroes it) and restores its values.
      final eyeOn = find.byIcon(Icons.visibility_outlined);
      expect(eyeOn, findsOneWidget);
      await tester.tap(eyeOn);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Zone hidden · tap the eye to restore it'), findsOneWidget);
      expect(find.text('Original · no adjustments'), findsWidgets);
      expect(find.text('AFTER · EDITED'), findsNothing);

      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      expect(find.text('Color Grading · non-destructive'), findsWidgets);

      // Reset arrow on the zone returns it to identity.
      await tester.tap(find.byTooltip('Reset zone'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Original · no adjustments'), findsWidgets);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('effects panel exposes texture, clarity, dehaze, vignette style and shape sliders', (tester) async {
      await pumpWorkspace(tester);
      await tester.tap(find.text('EFFECTS'));
      await tester.pump(const Duration(milliseconds: 300));

      PcSlider sliderLabeled(String label, {bool last = false}) {
        final f = find.byWidgetPredicate((w) => w is PcSlider && w.label == label);
        expect(f, findsWidgets, reason: 'missing slider $label');
        return tester.widget<PcSlider>(last ? f.last : f.first);
      }

      await tester.ensureVisible(find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Texture'));
      await tester.pump(const Duration(milliseconds: 100));
      sliderLabeled('Texture').onChanged(35);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Clarity').onChanged(40);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Dehaze').onChanged(25);
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Custom look'), findsWidgets);
      expect(find.textContaining('Clarity, Texture, Dehaze'), findsWidgets);

      // Vignette can go negative and uses the signed value.
      await tester.ensureVisible(find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Vignette'));
      await tester.pump(const Duration(milliseconds: 100));
      sliderLabeled('Vignette').onChanged(-45);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Midpoint').onChanged(70);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Roundness').onChanged(60);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Feather').onChanged(30);
      await tester.pump(const Duration(milliseconds: 120));
      sliderLabeled('Highlights', last: true).onChanged(50);
      await tester.pump(const Duration(milliseconds: 120));
      expect(sliderLabeled('Vignette').value, closeTo(-45, 0.001));
      expect(sliderLabeled('Midpoint').value, closeTo(70, 0.001));
      expect(sliderLabeled('Roundness').value, closeTo(60, 0.001));
      expect(sliderLabeled('Feather').value, closeTo(30, 0.001));
      expect(sliderLabeled('Highlights', last: true).value, closeTo(50, 0.001));

      // Vignette dropdown switches to Colour Priority.
      final dropdown = find.byWidgetPredicate(
          (w) => w is PcMiniDropdown && w.options.contains('Highlight Priority'));
      expect(dropdown, findsOneWidget);
      await tester.ensureVisible(dropdown);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(dropdown);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('Color Priority').last);
      await tester.pump(const Duration(milliseconds: 250));
      final dd = tester.widget<PcMiniDropdown>(dropdown);
      expect(dd.selectedIndex, 1);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      await settleTimers(tester);
    });

    testWidgets('saving a preset writes to My Presets and appears in the preset list', (tester) async {
      await pumpWorkspace(tester);
      await tester.tap(find.text('COLOR MIXER'));
      await tester.pump(const Duration(milliseconds: 300));
      final hueFinder = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Hue');
      await tester.ensureVisible(hueFinder.first);
      await tester.pump(const Duration(milliseconds: 150));
      tester.widget<PcSlider>(hueFinder.first).onChanged(60);
      await tester.pump(const Duration(milliseconds: 150));

      await tester.tap(find.text('Save preset'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Save preset…'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
        'My Test Look',
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Preset saved to My Presets'), findsOneWidget);
      final saved = LocalStore.getJsonList(LocalStore.kCustomPresets);
      expect(saved, hasLength(1));
      expect(saved.first['name'], 'My Test Look');
      expect(find.text('MY PRESETS'), findsOneWidget);
      expect(find.text('My Test Look'), findsWidgets);

      // The saved look can be re-applied after resetting the photo.
      await tester.tap(find.text('Reset').first);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('My Test Look').first);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      expect(find.textContaining('parameters · non-destructive'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('a project hides samples and built-in presets but keeps My Presets', (tester) async {
      await LocalStore.setJsonList(LocalStore.kCustomPresets, [
        {
          'name': 'My Kept Look',
          'adj': const ToneAdjustments(exposure: 0.4).toJson(),
          'created': 1,
        },
      ]);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: const PcWorkspace(showSamples: false, showBuiltInPresets: false),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('Golden Hour Lake.jpg'), findsNothing);
      expect(find.text('No photos yet.\nImport a file to begin.'), findsOneWidget);
      expect(find.text('GOLDEN HOUR'), findsNothing);
      expect(find.text('Golden Hour Classic'), findsNothing);
      expect(find.text('MY PRESETS'), findsOneWidget);
      expect(find.text('My Kept Look'), findsWidgets);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('hidden built-in presets explain themselves when no custom presets exist', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: const PcWorkspace(showBuiltInPresets: false),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('GOLDEN HOUR'), findsNothing);
      expect(find.text('Built-in presets are hidden in this project.'), findsOneWidget);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });
  });

  group('preset deletion, numeric sliders, drafts & close guard', () {
    test('project drafts round-trip through local storage', () async {
      final d = PcProjectDraft(
        id: 'p1',
        name: 'Dovolenka',
        updated: 123,
        activeRef: 'sample-0',
        saved: true,
        photos: [
          PcProjectPhoto(
            ref: 'sample-0',
            name: 'Golden Hour Lake.jpg',
            adj: const ToneAdjustments(exposure: 0.5, texture: 20),
            preset: const PcAppliedPreset(
              name: 'My Look',
              base: ToneAdjustments(exposure: 0.5),
              amount: 80,
              custom: true,
            ),
          ),
        ],
      );
      await PcProjectStore.upsert(d);
      final back = PcProjectStore.load();
      expect(back, hasLength(1));
      expect(back.first.name, 'Dovolenka');
      expect(back.first.saved, isTrue);
      expect(back.first.activeRef, 'sample-0');
      expect(back.first.photos.single.adj.exposure, 0.5);
      expect(back.first.photos.single.adj.texture, 20);
      expect(back.first.photos.single.preset?.name, 'My Look');
      expect(back.first.photos.single.preset?.amount, 80);
      expect(back.first.photos.single.preset?.custom, isTrue);
      await PcProjectStore.remove('p1');
      expect(PcProjectStore.load(), isEmpty);
    });

    test('draft remembers sample and built-in preset visibility, legacy drafts default to shown', () {
      final legacy = PcProjectDraft.fromJson({
        'id': 'old',
        'name': 'Old',
        'updated': 1,
        'photos': [
          {'ref': 'lib-a', 'name': 'A.jpg', 'adj': const ToneAdjustments(exposure: 0.2).toJson()},
        ],
      });
      expect(legacy, isNotNull);
      expect(legacy!.showSamples, isTrue);
      expect(legacy.showBuiltInPresets, isTrue);

      const d = PcProjectDraft(
        id: 'p2',
        name: 'Clean',
        updated: 2,
        photos: [
          PcProjectPhoto(ref: 'lib-a', name: 'A.jpg', adj: ToneAdjustments(exposure: 0.2)),
        ],
        showSamples: false,
        showBuiltInPresets: false,
      );
      final back = PcProjectDraft.fromJson(d.toJson())!;
      expect(back.showSamples, isFalse);
      expect(back.showBuiltInPresets, isFalse);
    });

    testWidgets('typed number in the slider value box updates the edit and keeps the slider', (tester) async {
      await pumpWorkspace(tester);
      final exposure = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
      expect(exposure, findsOneWidget);
      final field = find.descendant(of: exposure, matching: find.byType(TextField));
      expect(field, findsOneWidget);

      await tester.enterText(field, '1.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<PcSlider>(exposure).value, closeTo(1.5, 0.001));
      expect(tester.widget<TextField>(field).controller!.text, '+1.50');
      expect(find.text('AFTER · EDITED'), findsOneWidget);

      // Comma decimal mark and clamping still work.
      await tester.enterText(field, '99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));
      final maxV = tester.widget<PcSlider>(exposure).max;
      expect(tester.widget<PcSlider>(exposure).value, closeTo(maxV, 0.001));

      // Invalid text snaps back to the current value instead of throwing.
      await tester.enterText(field, 'abc');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<PcSlider>(exposure).value, closeTo(maxV, 0.001));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('custom preset can be deleted from My Presets and stays deleted', (tester) async {
      await LocalStore.setJsonList(LocalStore.kCustomPresets, [
        {
          'name': 'Delete Me',
          'adj': const ToneAdjustments(exposure: 0.5, vignette: 20).toJson(),
          'created': 1,
        },
      ]);
      await pumpWorkspace(tester);
      expect(find.text('MY PRESETS'), findsOneWidget);
      expect(find.text('Delete Me'), findsOneWidget);
      expect(find.byTooltip('Delete preset'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete preset'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Delete preset?'), findsOneWidget);

      // Cancel keeps it.
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(LocalStore.getJsonList(LocalStore.kCustomPresets), hasLength(1));
      expect(find.text('Delete Me'), findsOneWidget);

      // Confirm removes it from storage and from the list.
      await tester.tap(find.byTooltip('Delete preset'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Delete'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(LocalStore.getJsonList(LocalStore.kCustomPresets), isEmpty);
      expect(find.text('Delete Me'), findsNothing);
      expect(find.text('MY PRESETS'), findsNothing);
      expect(PcProjectStore.load(), isEmpty);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('edits auto-save as a draft, start screen resumes and deletes it', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 150));

      // Open the first sample from the start screen.
      await tester.tap(find.text('Golden Hour Lake.jpg').last);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('CATALOG'), findsOneWidget);

      // Apply a preset → edit + auto-saved draft.
      await tester.tap(find.text('Golden Hour Classic'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      var drafts = PcProjectStore.load();
      expect(drafts, hasLength(1));
      expect(drafts.first.name, 'Golden Hour Lake');
      expect(drafts.first.saved, isFalse);
      expect(drafts.first.photos.single.preset?.name, 'Golden Hour Classic');
      expect(drafts.first.photos.single.adj.exposure, greaterThan(0));

      // File → Start Screen shows the draft.
      await tester.tap(find.text('File'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Start Screen'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Unfinished projects'), findsOneWidget);
      expect(find.text('DRAFT'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.byTooltip('Delete project'), findsOneWidget);

      // Continue restores the edits.
      await tester.tap(find.text('Continue'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      expect(find.text('Golden Hour Classic'), findsWidgets);

      // Back again and delete the draft from the start screen.
      await tester.tap(find.text('File'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Start Screen'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip('Delete project'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Delete unfinished project?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(PcProjectStore.load(), isEmpty);
      expect(find.text('Unfinished projects'), findsNothing);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('draft strip scrolls with the mouse wheel and arrow buttons when there are many drafts', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (var i = 1; i <= 6; i++) {
        await PcProjectStore.upsert(PcProjectDraft(
          id: 'p$i',
          name: 'Draft $i',
          updated: i,
          activeRef: 'sample-0',
          photos: [
            PcProjectPhoto(
              ref: 'sample-0',
              name: 'Golden Hour Lake.jpg',
              adj: const ToneAdjustments(exposure: 0.2),
            ),
          ],
        ));
      }
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Unfinished projects'), findsOneWidget);
      expect(find.text('Draft 6'), findsOneWidget);
      expect(find.text('Draft 1'), findsNothing);
      expect(find.byTooltip('Scroll drafts left'), findsOneWidget);
      expect(find.byTooltip('Scroll drafts right'), findsOneWidget);

      final list = find.byKey(const Key('pc-drafts-list'));
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
      expect(scrollable.position.pixels, 0);

      // A vertical mouse wheel over the horizontal strip scrolls it sideways.
      final center = tester.getCenter(list);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 400)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(scrollable.position.pixels, closeTo(400, 0.01));

      // Arrow buttons advance one card at a time all the way to the end.
      await tester.tap(find.byTooltip('Scroll drafts right'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(scrollable.position.pixels, closeTo(400 + 298, 0.5));
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byTooltip('Scroll drafts right'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(scrollable.position.pixels, closeTo(scrollable.position.maxScrollExtent, 0.5));
      expect(find.text('Draft 1'), findsOneWidget);

      // And the left arrow brings the first draft back.
      for (var i = 0; i < 8; i++) {
        await tester.tap(find.byTooltip('Scroll drafts left'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(scrollable.position.pixels, closeTo(0, 0.5));
      expect(find.text('Draft 1'), findsNothing);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('closing with unsaved edits asks to save / export / keep as draft', (tester) async {
      await pumpWorkspace(tester);
      expect(PcDesktopBridge.instance.onCloseRequested, isNotNull);

      // No edits yet → closing proceeds immediately.
      PcDesktopBridge.instance.simulateCloseRequest();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));
      expect(PcDesktopBridge.instance.debugCloseCalls, 1);
      expect(find.text('Save your project before closing?'), findsNothing);

      // Make an edit.
      final exposure = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
      tester.widget<PcSlider>(exposure).onChanged(1.0);
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('AFTER · EDITED'), findsOneWidget);

      // Close request → dialog, nothing closed yet, draft already safe.
      PcDesktopBridge.instance.simulateCloseRequest();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Save your project before closing?'), findsOneWidget);
      expect(find.text('Save & close'), findsOneWidget);
      expect(find.text('Export…'), findsOneWidget);
      expect(find.text('Keep as draft & close'), findsOneWidget);
      expect(PcDesktopBridge.instance.debugCloseCalls, 1);
      expect(PcProjectStore.load(), hasLength(1));
      expect(PcProjectStore.load().first.saved, isFalse);

      // Cancel keeps the app open.
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Save your project before closing?'), findsNothing);
      expect(PcDesktopBridge.instance.debugCloseCalls, 1);

      // Second close request → "Save & close" stores a saved draft and closes.
      PcDesktopBridge.instance.simulateCloseRequest();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Save your project before closing?'), findsOneWidget);
      await tester.tap(find.text('Save & close'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(PcDesktopBridge.instance.debugCloseCalls, 2);
      expect(PcProjectStore.load().single.saved, isTrue);
      expect(PcProjectStore.load().single.photos.single.adj.exposure, closeTo(1.0, 0.001));

      // Saved project → next close request doesn't ask again.
      PcDesktopBridge.instance.simulateCloseRequest();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(PcDesktopBridge.instance.debugCloseCalls, 3);
      expect(find.text('Save your project before closing?'), findsNothing);

      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('keep as draft & close keeps the work on the start screen', (tester) async {
      await pumpWorkspace(tester);
      final exposure = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
      tester.widget<PcSlider>(exposure).onChanged(-0.7);
      await tester.pump(const Duration(milliseconds: 120));

      PcDesktopBridge.instance.simulateCloseRequest();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Save your project before closing?'), findsOneWidget);
      await tester.tap(find.text('Keep as draft & close'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(PcDesktopBridge.instance.debugCloseCalls, 1);
      final drafts = PcProjectStore.load();
      expect(drafts, hasLength(1));
      expect(drafts.single.saved, isFalse);
      expect(drafts.single.name, 'Golden Hour Lake');

      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });
  });

  group('masks (Lightroom-style local adjustments)', () {
    const linearTop = MaskLayer(
      id: 'm1',
      name: 'Linear 1',
      kind: MaskKind.linear,
      points: [Offset(0.5, 0.94), Offset(0.5, 0.06)],
      adjust: MaskAdjust(exposure: 1.0),
    );
    const radialMid = MaskLayer(
      id: 'm2',
      name: 'Radial 1',
      kind: MaskKind.radial,
      points: [Offset(0.5, 0.5), Offset(0.72, 0.5)],
      feather: 40,
      adjust: MaskAdjust(contrast: 25, highlights: -20),
    );
    const brushStroke = MaskLayer(
      id: 'm3',
      name: 'Brush 1',
      kind: MaskKind.brush,
      radius: 0.08,
      points: [Offset(0.2, 0.6), Offset(0.5, 0.6), Offset(0.8, 0.6)],
      adjust: MaskAdjust(shadows: 40, clarity: 20),
    );

    test('mask layers round-trip through JSON while legacy drafts stay valid', () {
      final adj = ToneAdjustments(exposure: 0.2, masks: const [linearTop, radialMid, brushStroke]);
      expect(adj.hasActiveMasks, isTrue);
      expect(adj.hasPixelEffects, isTrue);
      expect(adj.isIdentity, isFalse);
      expect(adj.activeMaskCount, 3);

      final back = ToneAdjustments.fromJson(adj.toJson());
      expect(back.exposure, closeTo(0.2, 1e-9));
      expect(back.masks, hasLength(3));
      expect(back.masks[0].kind, MaskKind.linear);
      expect(back.masks[0].points, linearTop.points);
      expect(back.masks[0].adjust, const MaskAdjust(exposure: 1.0));
      expect(back.masks[1].kind, MaskKind.radial);
      expect(back.masks[1].feather, 40);
      expect(back.masks[1].adjust.contrast, 25);
      expect(back.masks[1].adjust.highlights, -20);
      expect(back.masks[2].kind, MaskKind.brush);
      expect(back.masks[2].radius, 0.08);
      expect(back.masks[2].points, brushStroke.points);
      expect(back.masks[2].adjust.shadows, 40);
      expect(back.masks[2].adjust.clarity, 20);
      expect(describeAdjustments(back), contains('Masks'));
      expect(editCount(back), 4); // exposure + 3 active masks

      // Older drafts / presets have no "masks" key at all.
      final legacy = ToneAdjustments.fromJson(const {'exposure': 0.5});
      expect(legacy.masks, isEmpty);
      expect(legacy.isIdentity, isFalse);
      expect(ToneAdjustments.fromJson(ToneAdjustments.identity.toJson()).isIdentity, isTrue);

      // A masks list that is present but empty is not an edit by itself.
      expect(ToneAdjustments.fromJson(const {'masks': []}).isIdentity, isTrue);

      // Malformed layers are skipped, ids and kinds are validated.
      final messy = ToneAdjustments.fromJson(const {
        'masks': [
          {'kind': 'radial'},
          'oops',
          42,
          {
            'id': 'ok',
            'kind': 'brush',
            'points': [
              [0.5, 0.5]
            ],
            'adj': {'exposure': 0.5}
          },
        ],
      });
      expect(messy.masks, hasLength(1));
      expect(messy.masks.single.id, 'ok');
      expect(messy.masks.single.kind, MaskKind.brush);
      expect(messy.masks.single.name, 'Brush');
      expect(messy.masks.single.adjust.exposure, 0.5);
      expect(messy.hasActiveMasks, isTrue);
    });

    test('a mask without local sliders (or disabled / transparent) does not touch pixels', () {
      const noSliders = MaskLayer(
        id: 'n1',
        name: 'Linear 1',
        kind: MaskKind.linear,
        points: [Offset(0.5, 0.9), Offset(0.5, 0.1)],
      );
      final idle = ToneAdjustments(masks: const [noSliders]);
      expect(idle.hasActiveMasks, isFalse);
      expect(idle.hasPixelEffects, isFalse);
      expect(idle.isIdentity, isFalse); // still kept in drafts / edit map
      expect(editCount(idle), 0);
      expect(describeAdjustments(idle), 'Custom');
      final src = uniform(24, 24, 100, 100, 100);
      expect(pxR(renderToneImage(src, idle), 12, 2), 100);

      final off = ToneAdjustments(masks: [linearTop.copyWith(enabled: false)]);
      expect(off.hasActiveMasks, isFalse);
      expect(pxR(renderToneImage(src, off), 12, 2), 100);

      final clear = ToneAdjustments(masks: [linearTop.copyWith(opacity: 0)]);
      expect(clear.hasActiveMasks, isTrue);
      expect(pxR(renderToneImage(src, clear), 12, 2), 100);
    });

    test('linear mask applies local exposure only inside its gradient', () {
      final src = uniform(40, 40, 100, 100, 100);
      final adj = ToneAdjustments(masks: const [
        MaskLayer(
          id: 'l1',
          name: 'Linear 1',
          kind: MaskKind.linear,
          points: [Offset(0.5, 0.92), Offset(0.5, 0.08)],
          adjust: MaskAdjust(exposure: 1.0),
        ),
      ]);
      final out = renderToneImage(src, adj);
      // Top row is fully inside (+1 EV ≈ 200), bottom row is untouched.
      expect(pxR(out, 20, 1), greaterThan(190));
      expect(pxR(out, 20, 38), closeTo(100, 1));
      // The gradient spans the full width and transitions smoothly.
      expect(pxR(out, 2, 1), closeTo(pxR(out, 37, 1), 1));
      expect(pxR(out, 20, 19), greaterThan(pxR(out, 20, 30)));
      expect(pxR(out, 20, 30), greaterThan(pxR(out, 20, 38)));
    });

    test('radial mask brightens the centre (and outside when inverted)', () {
      final src = uniform(60, 60, 100, 100, 100);
      final radial = MaskLayer(
        id: 'r1',
        name: 'Radial 1',
        kind: MaskKind.radial,
        points: const [Offset(0.5, 0.5), Offset(0.85, 0.5)],
        feather: 40,
        adjust: const MaskAdjust(exposure: 0.8),
      );
      final out = renderToneImage(src, ToneAdjustments(masks: [radial]));
      expect(pxR(out, 30, 30), greaterThan(165));
      expect(pxR(out, 1, 1), closeTo(100, 1));

      final inverted = radial.copyWith(points: const [Offset(0.2, 0.2), Offset(0.35, 0.2)], inverted: true);
      final outInv = renderToneImage(src, ToneAdjustments(masks: [inverted]));
      expect(pxR(outInv, 12, 12), closeTo(100, 2));
      expect(pxR(outInv, 58, 58), greaterThan(165));
    });

    test('brush mask follows the painted stroke and respects opacity', () {
      final src = uniform(60, 60, 100, 100, 100);
      final brush = MaskLayer(
        id: 'b1',
        name: 'Brush 1',
        kind: MaskKind.brush,
        radius: 0.1,
        points: const [Offset(0.25, 0.5), Offset(0.75, 0.5)],
        adjust: const MaskAdjust(exposure: 1.0),
      );
      final out = renderToneImage(src, ToneAdjustments(masks: [brush]));
      expect(pxR(out, 30, 30), greaterThan(190));
      expect(pxR(out, 30, 3), closeTo(100, 1)); // above the stroke
      expect(pxR(out, 2, 30), closeTo(100, 1)); // before the stroke starts

      final half = brush.copyWith(opacity: 50);
      final outHalf = renderToneImage(src, ToneAdjustments(masks: [half]));
      expect(pxR(outHalf, 30, 30), closeTo(150, 3));

      // Brush coverage helpers agree with the rasterizer.
      expect(brushWeightAt(brushStamps(brush, 1.0), 0.1, 50, 30.5, 30.5, 60, 60), closeTo(1.0, 0.02));
      expect(brushWeightAt(brushStamps(brush, 1.0), 0.1, 50, 30.5, 3.5, 60, 60), 0);
    });

    test('local colour sliders stay inside the mask area', () {
      final red = uniform(40, 40, 200, 60, 60);
      const desat = MaskLayer(
        id: 's1',
        name: 'Linear 1',
        kind: MaskKind.linear,
        points: [Offset(0.5, 0.9), Offset(0.5, 0.1)],
        adjust: MaskAdjust(saturation: -100),
      );
      final out = renderToneImage(red, ToneAdjustments(masks: const [desat]));
      final topGap = pxR(out, 20, 1) - pxG(out, 20, 1);
      final bottomGap = pxR(out, 20, 38) - pxG(out, 20, 38);
      expect(topGap, lessThan(40));
      expect(bottomGap, greaterThan(100));
    });

    test('masks survive project drafts and preset interpolation', () {
      final adj = ToneAdjustments(exposure: 0.2, masks: const [linearTop, radialMid]);
      final draft = PcProjectDraft(
        id: 'd-masks',
        name: 'Masks',
        updated: 1,
        activeRef: 'sample-0',
        photos: [PcProjectPhoto(ref: 'sample-0', name: 'a.jpg', adj: adj)],
      );
      final back = PcProjectDraft.fromJson(draft.toJson())!;
      expect(back.photos.single.adj.masks, hasLength(2));
      expect(back.photos.single.adj.masks.first.adjust.exposure, 1.0);
      expect(back.photos.single.adj.masks[1].adjust.highlights, -20);

      // A preset that carries masks keeps them at any strength.
      final preset = ToneAdjustments(exposure: 1, masks: const [radialMid]);
      final half = ToneAdjustments.lerp(ToneAdjustments.identity, preset, 0.5);
      expect(half.exposure, closeTo(0.5, 1e-6));
      expect(half.masks.single.kind, MaskKind.radial);
      expect(half.masks.single.adjust.contrast, 25);

      // A preset without masks leaves the photo's masks untouched.
      final kept = ToneAdjustments.lerp(
        const ToneAdjustments(masks: [linearTop]),
        const ToneAdjustments(exposure: 1),
        0.5,
      );
      expect(kept.exposure, closeTo(0.5, 1e-6));
      expect(kept.masks.single.id, 'm1');
    });

    testWidgets('Masking panel: place, drag, adjust, invert, hide and delete masks on the photo', (tester) async {
      await pumpWorkspace(tester);
      await tester.tap(find.text('MASKING'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No masks yet. Linear, Radial and Brush appear here once placed.'), findsOneWidget);
      expect(find.text('Original · no adjustments'), findsWidgets);

      // Arm the Linear tool → hint chip appears and the on-canvas overlay arms.
      final linearBtn = find.byKey(const ValueKey<String>('pc-mask-tool-linear'));
      await tester.ensureVisible(linearBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(linearBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey<String>('pc-mask-hint')), findsOneWidget);
      expect(find.text('Drag on the photo: from where the effect starts to where it is strongest.'), findsWidgets);
      final overlay = find.byKey(const ValueKey<String>('pc-mask-overlay'));
      expect(overlay, findsOneWidget);

      // Drag on the photo (bottom → top) to place a sky gradient.
      final rect = tester.getRect(overlay);
      final start = Offset(rect.center.dx, rect.top + rect.height * 0.88);
      final end = Offset(rect.center.dx, rect.top + rect.height * 0.18);
      final g = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 20));
      await g.moveTo(Offset(rect.center.dx, rect.top + rect.height * 0.5));
      await tester.pump(const Duration(milliseconds: 20));
      await g.moveTo(end);
      await tester.pump(const Duration(milliseconds: 20));
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Linear 1'), findsOneWidget);
      final controls = find.byKey(const ValueKey<String>('pc-mask-controls'));
      expect(controls, findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-mask-hint')), findsOneWidget);
      expect(find.text('Drag the pins on the photo to move or resize this mask.'), findsWidgets);
      expect(find.text('AFTER · EDITED'), findsOneWidget);
      expect(find.text('Mask · non-destructive'), findsWidgets);

      PcSlider maskSlider(String label) => tester.widget<PcSlider>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('pc-mask-controls')),
              matching: find.byWidgetPredicate((w) => w is PcSlider && w.label == label),
            ),
          );
      for (final label in [
        'Feather', 'Opacity', 'Exposure', 'Contrast', 'Highlights', 'Shadows',
        'Temp', 'Tint', 'Saturation', 'Vibrance', 'Clarity', 'Dehaze',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pc-mask-controls')),
            matching: find.byWidgetPredicate((w) => w is PcSlider && w.label == label),
          ),
          findsOneWidget,
          reason: 'missing local mask slider $label',
        );
      }
      // A fresh mask starts with a gentle +0.35 EV so its effect is visible.
      expect(maskSlider('Exposure').value, closeTo(0.35, 0.001));
      maskSlider('Contrast').onChanged(40);
      await tester.pump(const Duration(milliseconds: 120));
      expect(maskSlider('Contrast').value, closeTo(40, 0.001));
      maskSlider('Saturation').onChanged(-30);
      await tester.pump(const Duration(milliseconds: 120));
      expect(maskSlider('Saturation').value, closeTo(-30, 0.001));

      // Invert the mask area.
      final invert = find.byKey(const ValueKey<String>('pc-mask-invert'));
      await tester.ensureVisible(invert);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(invert);
      await tester.pump(const Duration(milliseconds: 150));

      // Drag the end pin of the gradient to a new spot on the photo.
      final r2 = tester.getRect(find.byKey(const ValueKey<String>('pc-mask-overlay')));
      final pin = Offset(r2.left + r2.width * 0.5, r2.top + r2.height * 0.18);
      final g2 = await tester.startGesture(pin);
      await tester.pump(const Duration(milliseconds: 20));
      await g2.moveTo(Offset(r2.left + r2.width * 0.28, r2.top + r2.height * 0.3));
      await tester.pump(const Duration(milliseconds: 20));
      await g2.up();
      await tester.pump(const Duration(milliseconds: 150));

      // Auto-saved draft carries the mask, its sliders, invert flag and moved pin.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 50));
      final drafts = PcProjectStore.load();
      expect(drafts, isNotEmpty);
      final savedMasks = drafts.first.photos.first.adj.masks;
      expect(savedMasks, hasLength(1));
      expect(savedMasks.single.inverted, isTrue);
      expect(savedMasks.single.adjust.exposure, closeTo(0.35, 0.001));
      expect(savedMasks.single.adjust.contrast, closeTo(40, 0.001));
      expect(savedMasks.single.adjust.saturation, closeTo(-30, 0.001));
      expect(savedMasks.single.points[1].dx, lessThan(0.45));

      // Hide → the mask stays in the list but no longer edits pixels.
      final hideBtn = find.byTooltip('Hide mask');
      await tester.ensureVisible(hideBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(hideBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byTooltip('Show mask'), findsOneWidget);
      expect(find.text('Mask · non-destructive'), findsNothing);
      await tester.tap(find.byTooltip('Show mask'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byTooltip('Hide mask'), findsOneWidget);
      expect(find.text('Mask · non-destructive'), findsWidgets);

      // Radial gradient: arm, drag from the centre outwards.
      final radialBtn = find.byKey(const ValueKey<String>('pc-mask-tool-radial'));
      await tester.ensureVisible(radialBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(radialBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Drag on the photo from the centre outwards to set the size.'), findsWidgets);
      final r3 = tester.getRect(find.byKey(const ValueKey<String>('pc-mask-overlay')));
      final gc = await tester.startGesture(r3.center);
      await tester.pump(const Duration(milliseconds: 20));
      await gc.moveTo(Offset(r3.center.dx + r3.width * 0.18, r3.center.dy));
      await tester.pump(const Duration(milliseconds: 20));
      await gc.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Radial 1'), findsOneWidget);
      expect(maskSlider('Contrast').value, closeTo(0, 0.001));

      // Brush: arm, paint a stroke, then finish with Done.
      final brushBtn = find.byKey(const ValueKey<String>('pc-mask-tool-brush'));
      await tester.ensureVisible(brushBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(brushBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Paint on the photo. Each stroke becomes its own mask.'), findsWidgets);
      final r4 = tester.getRect(find.byKey(const ValueKey<String>('pc-mask-overlay')));
      final gb = await tester.startGesture(Offset(r4.left + r4.width * 0.3, r4.top + r4.height * 0.7));
      await tester.pump(const Duration(milliseconds: 20));
      await gb.moveTo(Offset(r4.left + r4.width * 0.4, r4.top + r4.height * 0.7));
      await tester.pump(const Duration(milliseconds: 20));
      await gb.moveTo(Offset(r4.left + r4.width * 0.5, r4.top + r4.height * 0.72));
      await tester.pump(const Duration(milliseconds: 20));
      await gb.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Brush 1'), findsOneWidget);
      // The brush stays armed for more strokes; Done ends mask editing.
      expect(find.text('Paint on the photo. Each stroke becomes its own mask.'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey<String>('pc-mask-done')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey<String>('pc-mask-hint')), findsNothing);
      expect(find.byKey(const ValueKey<String>('pc-mask-overlay')), findsNothing);

      // Selecting the brush row shows the brush Size slider.
      final brushRow = find.text('Brush 1');
      await tester.ensureVisible(brushRow);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(brushRow);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('pc-mask-controls')),
          matching: find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Size'),
        ),
        findsOneWidget,
      );

      // Delete all three masks → the photo returns to its original look.
      for (var i = 0; i < 3; i++) {
        final del = find.byTooltip('Delete mask').first;
        await tester.ensureVisible(del);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(del);
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.text('Original · no adjustments'), findsWidgets);
      expect(find.text('No masks yet. Linear, Radial and Brush appear here once placed.'), findsOneWidget);
      expect(find.text('AFTER · EDITED'), findsNothing);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });
  });

  group('RAW files (embedded camera preview)', () {
    // Little-endian TIFF EXIF block: Canon EOS R6, RF 24-70mm F2.8L, ISO 400,
    // 1/250 s, f/4, 50 mm.
    Uint8List tiffExif() {
      final out = Uint8List(188);
      final d = ByteData.sublistView(out);
      void u16(int o, int v) => d.setUint16(o, v, Endian.little);
      void u32(int o, int v) => d.setUint32(o, v, Endian.little);
      void ascii(int o, String s) {
        for (var i = 0; i < s.length; i++) {
          out[o + i] = s.codeUnitAt(i);
        }
      }

      void entry(int o, int tag, int type, int count, int value) {
        u16(o, tag);
        u16(o + 2, type);
        u32(o + 4, count);
        if (type == 3) {
          u16(o + 8, value);
        } else {
          u32(o + 8, value);
        }
      }

      out[0] = 0x49;
      out[1] = 0x49;
      u16(2, 42);
      u32(4, 8);
      u16(8, 4);
      entry(10, 0x010F, 2, 6, 128); // Make
      entry(22, 0x0110, 2, 13, 134); // Model
      entry(34, 0x0112, 3, 1, 1); // Orientation
      entry(46, 0x8769, 4, 1, 62); // Exif IFD pointer
      u32(58, 0);
      u16(62, 5);
      entry(64, 0x829A, 5, 1, 164); // ExposureTime 1/250
      entry(76, 0x829D, 5, 1, 172); // FNumber 4/1
      entry(88, 0x8827, 3, 1, 400); // ISO 400
      entry(100, 0x920A, 5, 1, 180); // FocalLength 50/1
      entry(112, 0xA434, 2, 17, 147); // LensModel
      u32(124, 0);
      ascii(128, 'Canon');
      ascii(134, 'Canon EOS R6');
      ascii(147, 'RF 24-70mm F2.8L');
      u32(164, 1);
      u32(168, 250);
      u32(172, 4);
      u32(176, 1);
      u32(180, 50);
      u32(184, 1);
      return out;
    }

    Uint8List withExif(Uint8List jpeg, Uint8List tiff) {
      final segLen = 2 + 6 + tiff.length;
      return Uint8List.fromList([
        ...jpeg.sublist(0, 2),
        0xFF, 0xE1, (segLen >> 8) & 0xFF, segLen & 0xFF,
        ...'Exif'.codeUnits, 0, 0,
        ...tiff,
        ...jpeg.sublist(2),
      ]);
    }

    test('extracts the largest embedded JPEG and reads EXIF shooting data', () {
      final image = img.Image(width: 320, height: 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 320; x++) {
          image.setPixelRgb(x, y, 30 + x * 180 ~/ 319, 40 + y * 160 ~/ 199, 120);
        }
      }
      final thumb = Uint8List.fromList(img.encodeJpg(img.copyResize(image, width: 80), quality: 70));
      final preview = withExif(Uint8List.fromList(img.encodeJpg(image, quality: 88)), tiffExif());
      // Fake RAW container: TIFF-like header, sensor noise, thumbnail, preview.
      final raw = Uint8List.fromList([
        0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00,
        ...List<int>.filled(48, 0x5A),
        ...thumb,
        ...List<int>.filled(64, 0xA5),
        ...preview,
        ...List<int>.filled(40, 0x33),
      ]);

      expect(isRawFileName('IMG_1234.CR2'), isTrue);
      expect(isRawFileName('DSC_0001.NEF'), isTrue);
      expect(isRawFileName('P1010001.RW2'), isTrue);
      expect(isRawFileName('IMG_1234.jpg'), isFalse);
      expect(isRawFileName('noext'), isFalse);
      expect(rawFormatOf('IMG_1234.cr3', Uint8List(0)), 'CR3');
      expect(rawFormatOf('DSC_0001.NEF', Uint8List(0)), 'NEF');

      final result = extractRawPreview(raw, name: 'IMG_1234.CR2');
      expect(result.jpeg, preview); // the preview, not the thumbnail
      expect(result.info.format, 'CR2');
      expect(result.info.camera, 'Canon EOS R6');
      expect(result.info.iso, 'ISO 400');
      expect(result.info.shutter, '1/250 s');
      expect(result.info.aperture, 'f/4');
      expect(result.info.focalLength, '50 mm');
      expect(result.info.lens, 'RF 24-70mm F2.8L');
      expect(result.info.width, 320);
      expect(result.info.height, 200);
      expect(result.info.details, 'Canon EOS R6 · ISO 400 · 1/250 s · f/4 · 50 mm');
      expect(result.info.label, startsWith('RAW · Canon EOS R6'));

      // The extracted preview is a real, decodable JPEG.
      final decoded = img.decodeJpg(result.jpeg);
      expect(decoded, isNotNull);
      expect(decoded!.width, 320);
      expect(pxR(decoded, 319, 0), greaterThan(pxR(decoded, 0, 0)));
    });

    test('RAW files without a complete embedded preview fail clearly', () {
      final plain = Uint8List.fromList(img.encodeJpg(uniform(16, 16, 100, 100, 100)));
      expect(
        () => extractRawPreview(Uint8List.fromList(List<int>.filled(2048, 0x10)), name: 'empty.DNG'),
        throwsA(isA<RawDecodeException>()),
      );
      // A truncated JPEG inside a RAW container is not accepted.
      expect(
        () => extractRawPreview(plain.sublist(0, plain.length ~/ 2), name: 'cut.ARW'),
        throwsA(isA<RawDecodeException>()),
      );
    });

    test('format sniffing, RawInfo JSON and label fallbacks', () {
      final rafHeader = Uint8List.fromList([...'FUJIFILMCCD-RAW '.codeUnits, ...List<int>.filled(16, 0)]);
      expect(rawFormatOf('mystery.bin', rafHeader), 'RAF');
      final cr3Header = Uint8List.fromList([0, 0, 0, 24, ...'ftypcrx '.codeUnits, ...List<int>.filled(16, 0)]);
      expect(rawFormatOf('mystery.bin', cr3Header), 'CR3');
      expect(rawFormatOf('mystery.bin', Uint8List.fromList([0x49, 0x49, 0x2A, 0x00, 0, 0, 0, 0])), 'RAW');

      const info = RawInfo(format: 'NEF', camera: 'NIKON Z 6', iso: 'ISO 800', shutter: '1/60 s', aperture: 'f/2.8');
      final back = RawInfo.fromJson(info.toJson());
      expect(back, info);
      expect(back!.label, 'RAW · NIKON Z 6 · ISO 800 · 1/60 s · f/2.8');
      expect(RawInfo.fromJson(null), isNull);
      expect(RawInfo.fromJson('junk'), isNull);
      expect(RawInfo.fromJson(const {'camera': 42})!.camera, '42');
      expect(RawInfo.fromJson(const {'camera': 42})!.label, 'RAW · 42');
      expect(RawInfo.fromJson(const {'width': '320', 'height': 200})!.width, 320);
      expect(const RawInfo(format: 'DNG').label, 'RAW');
    });

    test('library keeps RAW metadata across reloads and the catalog badges it RAW', () async {
      final jpeg = Uint8List.fromList(img.encodeJpg(uniform(40, 28, 130, 110, 90), quality: 82));
      const info = RawInfo(format: 'ARW', camera: 'SONY ILCE-7M4', iso: 'ISO 200', shutter: '1/500 s', aperture: 'f/5.6');
      final lib = await PhotoLibrary.instance.addBytes(jpeg, name: 'DSC01234.ARW', kind: 'import', raw: info);
      expect(lib, isNotNull);
      addTearDown(() => PhotoLibrary.instance.remove(lib!.id));
      expect(lib!.isRaw, isTrue);
      expect(lib.kindLabel, 'RAW');
      expect(lib.asPhoto.isRaw, isTrue);
      expect(lib.asPhoto.raw, info);
      expect(lib.toMeta()['raw'], info.toJson());

      await PhotoLibrary.instance.reload();
      final again = PhotoLibrary.instance.items.firstWhere((e) => e.id == lib.id);
      expect(again.raw, info);
      expect(again.kindLabel, 'RAW');

      final catalog = buildPcCatalog();
      final entry = catalog.firstWhere((p) => p.id == 'lib-${lib.id}');
      expect(entry.isRaw, isTrue);
      expect(entry.badge, 'RAW');
      expect(entry.raw, info);
      expect(entry.raw!.label, 'RAW · SONY ILCE-7M4 · ISO 200 · 1/500 s · f/5.6');
    });

    testWidgets('workspace shows the RAW chip with camera info while editing', (tester) async {
      final image = img.Image(width: 240, height: 160);
      for (var y = 0; y < 160; y++) {
        for (var x = 0; x < 240; x++) {
          image.setPixelRgb(x, y, 60 + x * 100 ~/ 239, 90 + y * 90 ~/ 159, 120);
        }
      }
      final preview = Uint8List.fromList(img.encodeJpg(image, quality: 85));
      const info = RawInfo(
        format: 'ARW',
        camera: 'SONY ILCE-7M4',
        iso: 'ISO 200',
        shutter: '1/500 s',
        aperture: 'f/5.6',
        focalLength: '35 mm',
      );
      final photo = PcPhoto(id: 'raw-test-1', name: 'DSC01234.ARW', bytes: preview, raw: info);

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: PcWorkspace(initialPhoto: photo)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const ValueKey<String>('pc-raw-chip')), findsOneWidget);
      expect(find.text('ARW · RAW'), findsOneWidget);
      expect(find.text('SONY ILCE-7M4 · ISO 200 · 1/500 s · f/5.6 · 35 mm'), findsOneWidget);
      expect(find.text('Original · no adjustments'), findsWidgets);

      // Edit → the RAW chip stays while developing.
      final exposure = tester.widget<PcSlider>(
        find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure'),
      );
      exposure.onChanged(0.8);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey<String>('pc-raw-chip')), findsOneWidget);
      expect(find.text('AFTER · EDITED'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    test('new mask and RAW strings have Slovak translations', () async {
      await PcSettings.instance.setLanguage('sk');
      expect(pcT('Masking'), 'Maskovanie');
      expect(pcT('Linear'), 'Lineárna');
      expect(pcT('Done'), 'Hotovo');
      expect(pcT('This RAW has no embedded preview'), 'Tento RAW nemá vložený náhľad');
      expect(pcT('RAW file · edited from the embedded camera preview'), contains('RAW súbor'));
      expect(pcT('Open camera RAW files too (CR2, CR3, NEF, ARW, DNG, RAF…).'), contains('RAW súbory'));
      await PcSettings.instance.setLanguage('en');
      expect(pcT('Masking'), 'Masking');
    });

    test('deletion and new-project option strings are translated in Slovak and Czech', () async {
      await PcSettings.instance.setLanguage('sk');
      expect(pcT('Delete photo…'), 'Zmazať fotku…');
      expect(pcT('Hide sample photo?'), 'Skryť ukážkovú fotku?');
      expect(pcT('Show sample photos'), 'Zobraziť ukážkové fotky');
      expect(pcT('Show built-in presets'), 'Zobraziť zabudované predvoľby');
      expect(pcT('Restore sample photos'), 'Obnoviť ukážkové fotky');
      expect(pcT('Built-in presets are hidden in this project.'), contains('Zabudované predvoľby'));
      await PcSettings.instance.setLanguage('cs');
      expect(pcT('Delete photo…'), 'Smazat fotku…');
      expect(pcT('Show sample photos'), 'Zobrazit ukázkové fotky');
      expect(pcT('Show built-in presets'), 'Zobrazit vestavěné předvolby');
      expect(pcT('Restore sample photos'), 'Obnovit ukázkové fotky');
      await PcSettings.instance.setLanguage('en');
      expect(pcT('Delete photo…'), 'Delete photo…');
    });

    test('Czech translations cover every Slovak key and translate the UI', () async {
      expect(pcCsTranslations.keys.toSet(), pcSkTranslations.keys.toSet());
      for (final entry in pcCsTranslations.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: 'empty Czech value for "${entry.key}"');
      }
      await PcSettings.instance.setLanguage('cs');
      expect(pcT('File'), 'Soubor');
      expect(pcT('Settings'), 'Nastavení');
      expect(pcT('Welcome to Zora Studio'), 'Vítejte v Zora Studio');
      expect(pcT('Slovenčina'), 'Slovenština');
      expect(pcT('Masking'), 'Maskování');
      expect(pcT('This RAW has no embedded preview'), 'Tento RAW nemá vložený náhled');
      expect(pcT('What\'s new in Zora Studio'), 'Co je nového v Zora Studio');
      expect(pcT('Install now'), 'Nainstalovat teď');
      await PcSettings.instance.setLanguage('en');
      expect(pcT('Masking'), 'Masking');
    });
  });

  group('automatic updates (desktop bridge)', () {
    Map<String, dynamic> updateState(
      String status, {
      String latest = '1.1.0',
      String current = '1.1.0',
      double percent = 0,
      String message = '',
      String notes = '',
      bool manual = false,
    }) =>
        {
          'status': status,
          'currentVersion': current,
          'latestVersion': latest,
          'percent': percent,
          'message': message,
          'notes': notes,
          'manual': manual,
        };

    Future<void> pumpShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 150));
    }

    const bannerKey = ValueKey<String>('pc-update-banner');

    test('update state parsing handles every status flag', () {
      final s = PcUpdateState.fromMap({
        'status': 'downloading',
        'currentVersion': '1.0.0',
        'latestVersion': '2.0.0',
        'percent': 240,
        'manual': true,
      });
      expect(s.isDownloading, isTrue);
      expect(s.isAvailable, isTrue);
      expect(s.percent, 100);
      expect(s.manual, isTrue);
      expect(const PcUpdateState(status: 'downloaded').isDownloaded, isTrue);
      expect(const PcUpdateState(status: 'up-to-date').isUpToDate, isTrue);
      expect(const PcUpdateState(status: 'error').isError, isTrue);
      expect(const PcUpdateState(status: 'unsupported').isUnsupported, isTrue);
      expect(const PcUpdateState(status: 'checking').isChecking, isTrue);
    });

    testWidgets('banner shows download progress, can be hidden and returns when the update is ready',
        (tester) async {
      // manual: true models the state after an in-dialog check, so the startup
      // "What's new" offer does not cover the banner under test here.
      PcDesktopBridge.instance
          .debugSetUpdateState(updateState('downloading', latest: '2.0.0', percent: 42, manual: true));
      await pumpShell(tester);
      expect(find.byKey(bannerKey), findsOneWidget);
      expect(find.text('New update available · v2.0.0'), findsOneWidget);
      expect(find.textContaining('Downloading update… 42 %'), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);

      await tester.tap(find.text('Hide'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(bannerKey), findsNothing);

      // Progress ticks keep a dismissed banner hidden.
      PcDesktopBridge.instance
          .debugSetUpdateState(updateState('downloading', latest: '2.0.0', percent: 78, manual: true));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(bannerKey), findsNothing);

      // Download finished → banner returns with "Restart & install".
      PcDesktopBridge.instance
          .debugSetUpdateState(updateState('downloaded', latest: '2.0.0', percent: 100, manual: true));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(bannerKey), findsOneWidget);
      expect(find.text('Update ready to install · v2.0.0'), findsOneWidget);
      expect(find.text('Restart & install'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      await tester.tap(find.text('Restart & install'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(PcDesktopBridge.instance.debugUpdateInstallCalls, 1);

      await tester.tap(find.text('Later'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(bannerKey), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('no update bridge means no banner and no automatic polling', (tester) async {
      await pumpShell(tester);
      expect(find.byKey(bannerKey), findsNothing);
      expect(PcUpdates.instance.isAvailable, isFalse);
      expect(PcUpdates.instance.currentVersion, PcUpdates.fallbackVersion);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
    });

    testWidgets('Settings → Check for updates opens the dialog and reflects every state', (tester) async {
      PcDesktopBridge.instance.debugSetUpdateState(updateState('idle', current: '1.0.0', latest: '1.0.0'));
      await pumpShell(tester);

      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
      // The main process flips the bridge state to "checking" as soon as the
      // manual check fires; mirror that so the next poll keeps the state.
      PcDesktopBridge.instance.debugSetUpdateState(
          updateState('checking', current: '1.0.0', latest: '1.0.0', manual: true));
      await tester.tap(find.text('Check for updates…'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 100));

      // Manual check fires immediately and shows progress feedback.
      expect(PcDesktopBridge.instance.debugUpdateCheckCalls, 1);
      expect(find.text('Zora Studio updates'), findsOneWidget);
      expect(find.text('Installed version: v1.0.0'), findsOneWidget);
      expect(find.text('Checking for updates…'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);

      // Up to date.
      PcDesktopBridge.instance.debugSetUpdateState(updateState('up-to-date', current: '2.0.0', latest: '2.0.0'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('You are up to date'), findsOneWidget);
      expect(find.text('Zora Studio v2.0.0'), findsOneWidget);

      // Failure with a short error code: calm localized text, no raw errors.
      PcDesktopBridge.instance.debugSetUpdateState(
          updateState('error', current: '2.0.0', latest: '2.0.0', message: 'network'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Update check failed'), findsOneWidget);
      expect(
        find.text('Couldn\'t reach GitHub. Check your internet connection and try again.'),
        findsOneWidget,
      );

      // "Check again" triggers another manual check.
      PcDesktopBridge.instance.debugSetUpdateState(
          updateState('checking', current: '2.0.0', latest: '2.0.0', manual: true));
      await tester.tap(find.text('Check again'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(PcDesktopBridge.instance.debugUpdateCheckCalls, 2);
      expect(find.text('Checking for updates…'), findsOneWidget);

      // New version downloading → downloaded → Restart & install. Manual
      // checks keep manual: true like the Electron main process does.
      PcDesktopBridge.instance.debugSetUpdateState(updateState('downloading',
          current: '2.0.0', latest: '2.1.0', percent: 30, manual: true, notes: '• Faster RAW previews'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('New update available · v2.1.0'), findsWidgets);
      expect(find.textContaining('Downloading update… 30 %'), findsWidgets);
      expect(find.text('What\'s new'), findsOneWidget);
      expect(find.text('• Faster RAW previews'), findsOneWidget);
      expect(find.text('Install now'), findsOneWidget);

      PcDesktopBridge.instance.debugSetUpdateState(updateState('downloaded',
          current: '2.0.0', latest: '2.1.0', percent: 100, manual: true, notes: '• Faster RAW previews'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Update ready to install · v2.1.0'), findsWidgets);
      await tester.tap(find.text('Restart & install').last);
      await tester.pump(const Duration(milliseconds: 60));
      expect(PcDesktopBridge.instance.debugUpdateInstallCalls, 1);
      expect(find.byKey(bannerKey), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Zora Studio updates'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('portable build shows the unsupported notice in the dialog', (tester) async {
      PcDesktopBridge.instance.debugSetUpdateState(updateState('unsupported', current: '1.0.0', latest: '1.0.0'));
      await pumpShell(tester);
      expect(find.byKey(bannerKey), findsNothing);

      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.text('Check for updates…'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Automatic updates are available in the installed desktop app.'), findsOneWidget);
      expect(find.text('Checking for updates…'), findsNothing);

      await tester.tap(find.text('Close'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('startup check offers What\'s new with Install now and Later once', (tester) async {
      PcDesktopBridge.instance.debugSetUpdateState(updateState(
        'downloading',
        current: '1.0.0',
        latest: '2.0.0',
        percent: 12,
        notes: '• Faster masks\n• RAW previews',
      ));
      await pumpShell(tester);

      const whatsNewKey = ValueKey<String>('pc-whats-new');
      expect(find.byKey(whatsNewKey), findsOneWidget);
      expect(find.text('What\'s new in Zora Studio'), findsOneWidget);
      expect(find.text('New update available · v2.0.0'), findsWidgets);
      expect(find.text('• Faster masks\n• RAW previews'), findsOneWidget);
      expect(find.text('Install now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      // Later just closes the card; the update keeps downloading quietly.
      await tester.tap(find.text('Later'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(whatsNewKey), findsNothing);
      expect(find.byKey(bannerKey), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);

      // Finishing the download does not pop the offer a second time.
      PcDesktopBridge.instance.debugSetUpdateState(updateState(
        'downloaded',
        current: '1.0.0',
        latest: '2.0.0',
        percent: 100,
        notes: '• Faster masks\n• RAW previews',
      ));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(whatsNewKey), findsNothing);
      expect(find.byKey(bannerKey), findsOneWidget);
      expect(find.text('Restart & install'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Install now from What\'s new installs as soon as the download finishes', (tester) async {
      PcDesktopBridge.instance.debugSetUpdateState(updateState(
        'downloading',
        current: '1.0.0',
        latest: '2.0.0',
        percent: 25,
        notes: 'Faster previews',
      ));
      await pumpShell(tester);
      expect(find.byKey(const ValueKey<String>('pc-whats-new')), findsOneWidget);

      await tester.tap(find.text('Install now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey<String>('pc-whats-new')), findsNothing);
      expect(PcUpdates.instance.installingNow, isTrue);
      expect(PcDesktopBridge.instance.debugUpdateInstallCalls, 0);
      expect(find.textContaining('Installing as soon as the download finishes.'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      PcDesktopBridge.instance.debugSetUpdateState(updateState(
        'downloaded',
        current: '1.0.0',
        latest: '2.0.0',
        percent: 100,
        notes: 'Faster previews',
      ));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 50));
      expect(PcDesktopBridge.instance.debugUpdateInstallCalls, 1);
      expect(PcUpdates.instance.installingNow, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('already downloaded update at startup installs right away from What\'s new',
        (tester) async {
      PcDesktopBridge.instance
          .debugSetUpdateState(updateState('downloaded', current: '1.0.0', latest: '2.0.0', percent: 100));
      await pumpShell(tester);
      expect(find.byKey(const ValueKey<String>('pc-whats-new')), findsOneWidget);
      // Missing release notes fall back to a short generic line.
      expect(find.text('Bug fixes, performance improvements and new features.'), findsOneWidget);
      expect(find.textContaining('Restart to finish installing. Your presets, drafts and settings stay untouched.'),
          findsOneWidget);

      await tester.tap(find.text('Install now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));
      expect(PcDesktopBridge.instance.debugUpdateInstallCalls, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
    });

    test('update errors map to short friendly localized text', () async {
      expect(pcUpdateErrorText('not-found'),
          'No published update was found yet. You are running the newest available version.');
      expect(pcUpdateErrorText('network'),
          'Couldn\'t reach GitHub. Check your internet connection and try again.');
      expect(pcUpdateErrorText('download'),
          'The update could not be downloaded. Check your internet connection and try again.');
      // Raw or unknown messages never reach the interface.
      expect(pcUpdateErrorText('HttpError: 404 Not Found — https://github.com/…'),
          'Couldn\'t check for updates right now. Please try again later.');
      expect(pcUpdateNotesText('   '), 'Bug fixes, performance improvements and new features.');
      expect(pcUpdateNotesText(' • Faster previews '), '• Faster previews');

      await PcSettings.instance.setLanguage('sk');
      expect(pcT('What\'s new in Zora Studio'), 'Čo je nové v Zora Studio');
      expect(pcT('Install now'), 'Nainštalovať teraz');
      expect(pcT('What\'s new'), 'Čo je nové');
      expect(pcT('Cancel'), 'Zrušiť');
      expect(pcT('Installing as soon as the download finishes.'), 'Nainštaluje sa hneď po stiahnutí.');
      expect(pcUpdateErrorText('network'),
          'Nepodarilo sa spojiť s GitHubom. Skontroluj pripojenie na internet a skús to znova.');
      expect(pcUpdateErrorText('not-found'),
          'Zatiaľ nie je zverejnená žiadna aktualizácia. Máš najnovšiu dostupnú verziu.');
      await PcSettings.instance.setLanguage('en');
    });
  });

  group('crop, history, detail, heal, ratings, batch & sample mode', () {
    Future<void> autosave(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> openSection(WidgetTester tester, String title) async {
      final f = find.text(title);
      expect(f, findsWidgets, reason: 'missing section $title');
      await tester.ensureVisible(f.first);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(f.first);
      await tester.pump(const Duration(milliseconds: 260));
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final f = find.byKey(ValueKey<String>(key));
      expect(f, findsOneWidget, reason: 'missing $key');
      await tester.ensureVisible(f);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 220));
    }

    Future<void> tapCatalogPhoto(WidgetTester tester, String name) async {
      final all = find.text(name);
      var done = false;
      for (var i = 0; i < all.evaluate().length; i++) {
        final c = tester.getCenter(all.at(i));
        if (c.dx > 20 && c.dx < 250 && c.dy > 80 && c.dy < 880) {
          await tester.tap(all.at(i));
          done = true;
          break;
        }
      }
      expect(done, isTrue, reason: 'catalog tile "$name" not found');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 200));
    }

    test('geometry round-trips, clamps and reports output sizes', () {
      const adj = ToneAdjustments(
        exposure: 0.5,
        cropX: 0.2,
        cropY: 0.1,
        cropW: 0.6,
        cropH: 0.5,
        quarterTurns: 1,
        straighten: 7.5,
      );
      final back = ToneAdjustments.fromJson(adj.toJson());
      expect(back.cropX, closeTo(0.2, 1e-9));
      expect(back.cropY, closeTo(0.1, 1e-9));
      expect(back.cropW, closeTo(0.6, 1e-9));
      expect(back.cropH, closeTo(0.5, 1e-9));
      expect(back.quarterTurns, 1);
      expect(back.straighten, closeTo(7.5, 1e-9));
      expect(adj.hasGeometry, isTrue);
      expect(adj.hasPixelEffects, isTrue);
      expect(adj.isIdentity, isFalse);

      // Bad crop values clamp into a valid frame.
      final clamped = ToneAdjustments.fromJson({
        'cropX': 0.9,
        'cropY': -3,
        'cropW': 0.0,
        'cropH': 3,
        'quarterTurns': -1,
        'straighten': 99,
      });
      expect(clamped.cropW, closeTo(0.04, 1e-9));
      expect(clamped.cropH, 1.0);
      expect(clamped.cropX, lessThanOrEqualTo(0.96 + 1e-9));
      expect(clamped.cropY, 0.0);
      expect(clamped.quarterTurns, 3);
      expect(clamped.straighten, 45.0);

      expect(orientedPhotoSize(const Size(400, 300), 1), const Size(300, 400));
      expect(orientedPhotoSize(const Size(400, 300), 2), const Size(400, 300));
      expect(orientedPhotoSize(const Size(400, 300), 3), const Size(300, 400));
      expect(orientedPhotoSize(const Size(400, 300), 4), const Size(400, 300));
      expect(orientedPhotoSize(const Size(400, 300), -1), const Size(300, 400));

      final out = adjustedPhotoSize(const Size(400, 300), adj);
      expect(out.width, closeTo(180, 0.001)); // 300 * 0.6
      expect(out.height, closeTo(200, 0.001)); // 400 * 0.5
      expect(adjustedPhotoSize(const Size(400, 300), adj, ignoreCrop: true), const Size(300, 400));

      // A look adopts another photo's geometry without touching its own tone.
      final moved = const ToneAdjustments(exposure: 1.2).withGeometryOf(adj);
      expect(moved.exposure, closeTo(1.2, 1e-9));
      expect(moved.cropX, closeTo(0.2, 1e-9));
      expect(moved.cropW, closeTo(0.6, 1e-9));
      expect(moved.quarterTurns, 1);
      expect(moved.straighten, closeTo(7.5, 1e-9));

      final noGeo = adj.withoutGeometry();
      expect(noGeo.hasGeometry, isFalse);
      expect(noGeo.exposure, closeTo(0.5, 1e-9));
      expect(noGeo.cropW, 1.0);
      expect(noGeo.quarterTurns, 0);
      expect(noGeo.straighten, 0.0);

      expect(decimalText(0.89), '0.89');
      expect(decimalText(1.73), '1.73');
      expect(decimalText(-0.5), '-0.5');
      expect(decimalText(0), '0');
      expect(signedDecimal(1.73), '+1.73');
      expect(signedDecimal(-0.89), '-0.89');
      expect(signedDecimal(0), '0');
    });

    test('crop, quarter turn and straighten render through the pixel pipeline', () {
      final src = img.Image(width: 40, height: 20);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 40; x++) {
          if (x < 20) {
            src.setPixelRgb(x, y, 220, 40, 40);
          } else {
            src.setPixelRgb(x, y, 40, 40, 220);
          }
        }
      }

      final cropped = renderToneImage(
          src, const ToneAdjustments(cropX: 0.5, cropY: 0, cropW: 0.5, cropH: 1));
      expect(cropped.width, 20);
      expect(cropped.height, 20);
      expect(pxB(cropped, 10, 10), greaterThan(180));
      expect(pxR(cropped, 10, 10), lessThan(80));

      final turned = renderToneImage(src, const ToneAdjustments(quarterTurns: 1));
      expect(turned.width, 20);
      expect(turned.height, 40);
      expect(pxR(turned, 10, 5), greaterThan(180));
      expect(pxB(turned, 10, 34), greaterThan(180));

      final straightened = renderToneImage(src, const ToneAdjustments(straighten: 8));
      expect(straightened.width, 40);
      expect(straightened.height, 20);
      expect(pxR(straightened, 10, 10), greaterThan(150));
      // Straighten covers the frame: corners sample real pixels, never black.
      expect(pxR(straightened, 30, 2) + pxB(straightened, 30, 2), greaterThan(150));
      expect(pxR(straightened, 30, 18) + pxB(straightened, 30, 18), greaterThan(150));
    });

    test('sharpening and noise reduction change detail pixels', () {
      final src = img.Image(width: 24, height: 24);
      for (var y = 0; y < 24; y++) {
        for (var x = 0; x < 24; x++) {
          final v = ((x ~/ 2 + y ~/ 2).isEven) ? 70 : 200;
          src.setPixelRgb(x, y, v, v, v);
        }
      }
      final base = renderToneImage(src, ToneAdjustments.identity);
      final sharp = renderToneImage(src, const ToneAdjustments(sharpness: 80));
      var sharpDiff = 0;
      for (var y = 2; y < 22; y++) {
        for (var x = 2; x < 22; x++) {
          sharpDiff += (pxR(sharp, x, y) - pxR(base, x, y)).abs();
        }
      }
      expect(sharpDiff, greaterThan(0));

      // Checkerboard noise: luminance NR pulls strong pixel noise toward its neighbours.
      final noisy = img.Image(width: 32, height: 32);
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 32; x++) {
          final v = (x + y).isEven ? 90 : 170;
          noisy.setPixelRgb(x, y, v, v, v);
        }
      }
      final rawNoise = renderToneImage(noisy, ToneAdjustments.identity);
      final clean = renderToneImage(noisy, const ToneAdjustments(noiseReduction: 100));
      double noiseContrast(img.Image im) {
        var total = 0;
        for (var y = 2; y < 30; y++) {
          for (var x = 2; x < 30; x++) {
            total += (pxR(im, x, y) - 130).abs();
          }
        }
        return total.toDouble();
      }

      expect(noiseContrast(clean), lessThan(noiseContrast(rawNoise) * 0.8));

      // Chroma NR smooths colour flicker while leaving the rest recognisable.
      final chroma = img.Image(width: 32, height: 32);
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 32; x++) {
          final even = (x + y).isEven;
          chroma.setPixelRgb(x, y, even ? 210 : 80, 140, even ? 80 : 200);
        }
      }
      final rawChroma = renderToneImage(chroma, ToneAdjustments.identity);
      final smoothChroma =
          renderToneImage(chroma, const ToneAdjustments(colorNoiseReduction: 100));
      double chromaSpread(img.Image im) {
        var total = 0;
        for (var y = 2; y < 30; y++) {
          for (var x = 2; x < 30; x++) {
            total += (pxR(im, x, y) - pxG(im, x, y)).abs();
          }
        }
        return total.toDouble();
      }

      expect(chromaSpread(smoothChroma), lessThan(chromaSpread(rawChroma)));
    });

    test('heal spots round-trip, clamp and blend a blemish toward its ring', () {
      final spot = HealSpot.fromJson({'x': 2.0, 'y': -1, 'radius': 9, 'strength': 400});
      expect(spot, isNotNull);
      expect(spot!.x, 1.0);
      expect(spot.y, 0.0);
      expect(spot.radius, closeTo(0.3, 1e-9));
      expect(spot.strength, 100.0);
      final tiny = HealSpot.fromJson({'x': 0.5, 'y': 0.5, 'radius': 0, 'strength': -5});
      expect(tiny!.radius, closeTo(0.003, 1e-9));
      expect(tiny.strength, 0.0);
      expect(HealSpot.fromJson({'x': 'bad'}), isNull);

      const adj = ToneAdjustments(exposure: 0.2, spots: [
        HealSpot(x: 0.5, y: 0.5, radius: 0.15, strength: 100),
        HealSpot(x: 0.2, y: 0.3, radius: 0.05, strength: 40),
      ]);
      final back = ToneAdjustments.fromJson(adj.toJson());
      expect(back.spots, hasLength(2));
      expect(back.spots.first.x, closeTo(0.5, 1e-9));
      expect(back.spots.first.strength, closeTo(100, 1e-9));
      expect(back.hasSpots, isTrue);
      expect(back.hasPixelEffects, isTrue);
      expect(back.isIdentity, isFalse);

      // JSON with too many dabs keeps the newest 80.
      final many = <Map<String, dynamic>>[
        for (var i = 0; i < 95; i++) {'x': 0.5, 'y': 0.5, 'radius': 0.03, 'strength': 60},
      ];
      expect(ToneAdjustments.fromJson({'spots': many}).spots, hasLength(80));

      // Preset strength interpolation keeps this photo's heal dabs.
      expect(ToneAdjustments.lerp(adj, ToneAdjustments.identity, 0.5).spots, hasLength(2));
      expect(adj.withoutGeometry().spots, hasLength(2));

      final src = uniform(48, 48, 180, 180, 180);
      for (var y = 0; y < 48; y++) {
        for (var x = 0; x < 48; x++) {
          final d = (x - 24) * (x - 24) + (y - 24) * (y - 24);
          if (d <= 36) src.setPixelRgb(x, y, 30, 30, 30);
        }
      }
      const heal = ToneAdjustments(spots: [
        HealSpot(x: 0.5, y: 0.5, radius: 0.15, strength: 100),
      ]);
      final healed = renderToneImage(src, heal);
      expect(pxR(src, 24, 24), 30); // original pixels stay untouched
      expect(pxR(healed, 24, 24), greaterThan(160));
      expect(pxR(healed, 24, 24), closeTo(180, 2));
      expect(pxR(healed, 2, 2), closeTo(180, 1));

      const zero = ToneAdjustments(spots: [
        HealSpot(x: 0.5, y: 0.5, radius: 0.15, strength: 0),
      ]);
      expect(pxR(renderToneImage(src, zero), 24, 24), 30);
    });

    test('renderPcExport crops before applying the long-edge limit', () async {
      final src = img.Image(width: 120, height: 80);
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 120; x++) {
          if (x < 60) {
            src.setPixelRgb(x, y, 220, 40, 40);
          } else {
            src.setPixelRgb(x, y, 40, 40, 220);
          }
        }
      }
      final photo = PcPhoto(
        id: 't',
        name: 'Test.jpg',
        bytes: Uint8List.fromList(img.encodeJpg(src, quality: 95)),
      );
      const adj = ToneAdjustments(cropX: 0.5, cropY: 0, cropW: 0.5, cropH: 1);

      final full = await renderPcExport(photo: photo, adj: adj, format: 'png');
      expect(full, isNotNull);
      final fullIm = img.decodePng(full!)!;
      expect(fullIm.width, 60);
      expect(fullIm.height, 80);
      expect(pxB(fullIm, 30, 40), greaterThan(170));
      expect(pxR(fullIm, 30, 40), lessThan(90));

      final limited = await renderPcExport(photo: photo, adj: adj, longEdge: 40, format: 'png');
      expect(limited, isNotNull);
      final limIm = img.decodePng(limited!)!;
      expect(limIm.width, 30);
      expect(limIm.height, 40);
      expect(pxB(limIm, 15, 20), greaterThan(170));
      expect(pxR(limIm, 15, 20), lessThan(90));
    });

    testWidgets('crop controls, decimal straighten and history undo/redo round-trip', (tester) async {
      await pumpWorkspace(tester);
      await openSection(tester, 'CROP & STRAIGHTEN');

      await tapKey(tester, 'pc-crop-toggle');
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-crop-done')), findsOneWidget);
      expect(find.text('Drag inside the frame to move; drag corners or edges to resize.'), findsOneWidget);

      await tapKey(tester, 'pc-crop-rotate');
      expect(find.textContaining('90°'), findsWidgets);

      await tapKey(tester, 'pc-crop-aspect-1:1');
      final straighten = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Straighten');
      expect(straighten, findsOneWidget);
      await tester.ensureVisible(straighten);
      await tester.pump(const Duration(milliseconds: 120));
      final sField = find.descendant(of: straighten, matching: find.byType(TextField));
      await tester.enterText(sField, '1,73');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(straighten).value, closeTo(1.73, 0.001));
      expect(tester.widget<TextField>(sField).controller!.text, '+1.73°');

      await tapKey(tester, 'pc-crop-done');
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsNothing);

      await autosave(tester);
      PcProjectPhoto savedPhoto() =>
          PcProjectStore.load().first.photos.firstWhere((p) => p.ref == 'sample-0');
      var saved = savedPhoto().adj;
      expect(saved.quarterTurns, 1);
      expect(saved.straighten, closeTo(1.73, 0.001));
      expect((saved.cropW - 1).abs() > 0.01 || (saved.cropH - 1).abs() > 0.01, isTrue);

      await openSection(tester, 'HISTORY');
      expect(find.text('Original'), findsWidgets);
      await tapKey(tester, 'pc-history-undo');
      await autosave(tester);
      // Undoing every crop step returns to the untouched original: no draft.
      expect(PcProjectStore.load(), isEmpty);

      await tapKey(tester, 'pc-history-redo');
      await autosave(tester);
      saved = savedPhoto().adj;
      expect(saved.straighten, closeTo(1.73, 0.001));
      expect(saved.quarterTurns, 1);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('crop zoom slider, quick pills, wheel zoom, panning and rotate-left', (tester) async {
      await pumpWorkspace(tester);
      await openSection(tester, 'CROP & STRAIGHTEN');
      await tapKey(tester, 'pc-crop-toggle');
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsOneWidget);

      final zoomF = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Zoom');
      expect(zoomF, findsOneWidget);
      double zoomPct() => tester.widget<PcSlider>(zoomF).value;
      final fitPct = zoomPct();
      expect(fitPct, greaterThan(1));
      expect(find.text('FIT'), findsOneWidget);
      expect(find.text('Fit'), findsWidgets); // quick pill (and bottom zoom bar)

      // 200% pill jumps to 200 % of the photo's real pixels.
      await tapKey(tester, 'pc-crop-zoom-2x');
      await tester.pump(const Duration(milliseconds: 150));
      expect(zoomPct(), closeTo(200, 0.6));
      expect(find.text('200%'), findsWidgets);
      expect(tester.widget<PcSlider>(zoomF).value, greaterThan(fitPct));

      // 100% pill shows actual pixels.
      await tapKey(tester, 'pc-crop-zoom-actual');
      await tester.pump(const Duration(milliseconds: 150));
      expect(zoomPct(), closeTo(100, 0.6));

      // Fit resets the zoom and re-activates the FIT chip.
      await tapKey(tester, 'pc-crop-zoom-fit');
      await tester.pump(const Duration(milliseconds: 150));
      expect(zoomPct(), closeTo(fitPct, 0.02));
      expect(find.text('FIT'), findsOneWidget);

      // Mouse wheel over the photo zooms in around the cursor.
      final viewer = find.byType(InteractiveViewer).first;
      final pointer = TestPointer(9, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(tester.getCenter(viewer)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(zoomPct(), greaterThan(fitPct * 1.1));
      expect(find.text('FIT'), findsNothing);

      // Zooming in via the pill then dragging the photo pans the zoomed view
      // (the crop covers the whole photo, so a primary drag pans instead).
      await tapKey(tester, 'pc-crop-zoom-2x');
      await tester.pump(const Duration(milliseconds: 150));
      Matrix4 zoomMatrix() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
          .transformationController!
          .value;
      final tx0 = zoomMatrix().getTranslation().x;
      final overlay = find.byKey(const ValueKey<String>('pc-crop-overlay'));
      await tester.dragFrom(tester.getCenter(overlay), const Offset(-60, 0));
      await tester.pump(const Duration(milliseconds: 150));
      final tx1 = zoomMatrix().getTranslation().x;
      expect(tx1, lessThan(tx0 - 5));

      // Counter-clockwise quarter turn.
      await tapKey(tester, 'pc-crop-rotate-left');
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('270°'), findsOneWidget);
      // Two clockwise turns bring it to 90°.
      await tapKey(tester, 'pc-crop-rotate');
      await tapKey(tester, 'pc-crop-rotate');
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('90°'), findsOneWidget);

      await tapKey(tester, 'pc-crop-done');
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsNothing);
      await autosave(tester);
      final saved = PcProjectStore.load().first.photos.firstWhere((p) => p.ref == 'sample-0').adj;
      expect(saved.quarterTurns, 1);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('tone curve presets, histogram modes and add, drag, neutralise, remove points', (tester) async {
      await pumpWorkspace(tester);
      await openSection(tester, 'TONE CURVE');
      final editorF = find.byType(PcCurveEditor);
      expect(editorF, findsOneWidget);
      PcCurveEditor ed() => tester.widget<PcCurveEditor>(editorF);
      Future<void> showEditor() async {
        await tester.ensureVisible(editorF);
        await tester.pump(const Duration(milliseconds: 160));
      }

      Future<void> doubleTapAt(Offset pos, {int gapMs = 60}) async {
        await tester.tapAt(pos);
        await tester.pump(Duration(milliseconds: gapMs));
        await tester.tapAt(pos);
        await tester.pump(const Duration(milliseconds: 350));
      }

      await showEditor();
      Offset at(double x, double y) {
        final r = tester.getRect(editorF);
        return Offset(r.left + x * r.width, r.top + (1 - y) * r.height);
      }

      // Every curve preset pill is offered.
      for (final id in ['s-curve', 'soft', 'punch', 'matte', 'lift', 'darken', 'linear']) {
        expect(find.byKey(ValueKey<String>('pc-curve-preset-$id')), findsOneWidget, reason: id);
      }

      // S-Curve applies its five-point shape and marks the look as custom.
      await tapKey(tester, 'pc-curve-preset-s-curve');
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().points, hasLength(5));
      expect(ed().points[1].dx, closeTo(0.25, 1e-6));
      expect(ed().points[1].dy, closeTo(0.17, 1e-6));
      expect(ed().points[3].dy, closeTo(0.83, 1e-6));
      expect(find.text('Custom look'), findsWidgets);

      // Histogram backdrop switches between luma and RGB channels.
      expect(ed().histogramMode, 0);
      await tapKey(tester, 'pc-curve-hist-rgb');
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().histogramMode, 1);
      await tapKey(tester, 'pc-curve-hist-luma');
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().histogramMode, 0);

      // Linear restores the neutral five-point curve.
      await tapKey(tester, 'pc-curve-preset-linear');
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().points, hasLength(5));

      // A single click on empty grid space adds a point immediately.
      await showEditor();
      await tester.tapAt(at(0.62, 0.75));
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().points, hasLength(6));
      expect(ed().points[3].dx, closeTo(0.62, 0.02));
      expect(ed().points[3].dy, closeTo(0.75, 0.02));

      // The second click of a quick double-click keeps that fresh point intact.
      await tester.tapAt(at(0.62, 0.75));
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().points, hasLength(6));
      expect(ed().points[3].dx, closeTo(0.62, 0.02));
      expect(ed().points[3].dy, closeTo(0.75, 0.02));

      // Right-click removes the fresh point again.
      await tester.tapAt(
        at(ed().points[3].dx, ed().points[3].dy),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(ed().points, hasLength(5));

      // Double-clicking empty grid space inserts a new control point.
      await showEditor();
      await doubleTapAt(at(0.40, 0.92));
      expect(ed().points, hasLength(6));
      expect(ed().points[2].dx, closeTo(0.40, 0.02));
      expect(ed().points[2].dy, closeTo(0.92, 0.02));

      // Right-clicking an interior point removes it again.
      await tester.tapAt(
        at(ed().points[2].dx, ed().points[2].dy),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(ed().points, hasLength(5));

      // Double-clicking a point neutralises it back onto the diagonal, even
      // with a slower desktop double-click (generous 650 ms window). A single
      // click, or two clicks spaced beyond the window, leaves the point alone.
      await tapKey(tester, 'pc-curve-preset-s-curve');
      await tester.pump(const Duration(milliseconds: 120));
      await showEditor();
      await tester.tapAt(at(0.25, 0.17));
      await tester.pump(const Duration(milliseconds: 120));
      // The tap window follows real desktop time, so wait it out for real.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 720)));
      await tester.tapAt(at(0.25, 0.17));
      await tester.pump(const Duration(milliseconds: 120));
      expect(ed().points[1].dy, closeTo(0.17, 1e-6));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 720)));
      await doubleTapAt(at(0.25, 0.17), gapMs: 420);
      expect(ed().points[1].dx, closeTo(0.25, 1e-6));
      expect(ed().points[1].dy, closeTo(0.25, 1e-6));

      // Horizontal drag moves an interior point's input while keeping output.
      await tapKey(tester, 'pc-curve-preset-linear');
      await tester.pump(const Duration(milliseconds: 120));
      await showEditor();
      await tester.dragFrom(at(0.25, 0.25), const Offset(36, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(ed().points, hasLength(5));
      expect(ed().points[1].dx, greaterThan(0.30));
      expect(ed().points[1].dy, closeTo(0.25, 1e-6));
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('Spot Heal mode adds, removes and undoes dabs one by one', (tester) async {
      await pumpWorkspace(tester);
      await openSection(tester, 'SPOT HEAL');
      await tapKey(tester, 'pc-heal-toggle');
      expect(find.byKey(const ValueKey<String>('pc-heal-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-heal-hint')), findsOneWidget);
      expect(find.text('Spots: 0'), findsOneWidget);

      final overlay = find.byKey(const ValueKey<String>('pc-heal-overlay'));
      final rect = tester.getRect(overlay);
      final p1 = Offset(rect.left + rect.width * 0.4, rect.top + rect.height * 0.45);
      final p2 = Offset(rect.left + rect.width * 0.62, rect.top + rect.height * 0.55);
      await tester.tapAt(p1);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Spots: 1'), findsOneWidget);
      await tester.tapAt(p2);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Spots: 2'), findsOneWidget);

      // Right-click on the first dab removes only it.
      await tester.tapAt(p1, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Spots: 1'), findsOneWidget);

      // Done leaves heal mode; the dabs stay on the photo.
      await tapKey(tester, 'pc-heal-done');
      expect(find.byKey(const ValueKey<String>('pc-heal-overlay')), findsNothing);
      expect(find.text('Spots: 1'), findsOneWidget);

      await autosave(tester);
      var saved = PcProjectStore.load().first.photos.firstWhere((p) => p.ref == 'sample-0').adj;
      expect(saved.spots, hasLength(1));
      expect(saved.spots.single.x, greaterThan(0.5)); // the second dab remains

      await openSection(tester, 'HISTORY');
      await tapKey(tester, 'pc-history-undo');
      expect(find.text('Spots: 2'), findsOneWidget);
      await tapKey(tester, 'pc-history-undo');
      expect(find.text('Spots: 1'), findsOneWidget);
      await tapKey(tester, 'pc-history-undo');
      expect(find.text('Spots: 0'), findsOneWidget);

      await autosave(tester);
      expect(PcProjectStore.load(), isEmpty);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('ratings, flags and the before/after compare wipe work', (tester) async {
      await pumpWorkspace(tester);
      final bar = find.byKey(const ValueKey<String>('pc-rating-bar'));
      expect(bar, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('pc-rating-star-4')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.descendant(of: bar, matching: find.byIcon(Icons.star_rounded)), findsNWidgets(4));
      expect(find.descendant(of: bar, matching: find.byIcon(Icons.star_outline_rounded)), findsNWidgets(1));

      await tester.tap(find.byKey(const ValueKey<String>('pc-flag-pick')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey<String>('pc-flag-reject')));
      await tester.pump(const Duration(milliseconds: 150));
      await autosave(tester);
      final rated = PcProjectStore.load().first.photos.firstWhere((p) => p.ref == 'sample-0');
      expect(rated.rating, 4);
      expect(rated.flag, 'reject');

      // Compare wipe renders the unedited frame and drags across the photo.
      final compareBtn = find.byKey(const ValueKey<String>('pc-compare-toggle'));
      await tester.tap(compareBtn);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 120));
      final overlay = find.byKey(const ValueKey<String>('pc-compare-overlay'));
      expect(overlay, findsOneWidget);
      final handle = find.byKey(const ValueKey<String>('pc-compare-handle'));
      expect(handle, findsOneWidget);
      expect(find.descendant(of: overlay, matching: find.text('BEFORE')), findsOneWidget);
      expect(find.descendant(of: overlay, matching: find.text('AFTER')), findsOneWidget);

      final before = tester.getCenter(handle);
      final r = tester.getRect(overlay);
      await tester.dragFrom(before, Offset(-r.width * 0.25, 0));
      await tester.pump(const Duration(milliseconds: 120));
      final after = tester.getCenter(handle);
      expect(after.dx, lessThan(before.dx - 10));

      // Compare turns off when crop mode opens.
      await tester.tap(compareBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(overlay, findsNothing);
      await tester.tap(compareBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(overlay, findsOneWidget);
      await openSection(tester, 'CROP & STRAIGHTEN');
      await tapKey(tester, 'pc-crop-toggle');
      expect(overlay, findsNothing);
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsOneWidget);
      await tapKey(tester, 'pc-crop-done');
      expect(find.byKey(const ValueKey<String>('pc-crop-overlay')), findsNothing);

      // Keyboard shortcuts update the review metadata (5 = rating, P = pick).
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.descendant(of: bar, matching: find.byIcon(Icons.star_rounded)), findsNWidgets(5));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump(const Duration(milliseconds: 150));
      await autosave(tester);
      final keys = PcProjectStore.load().first.photos.firstWhere((p) => p.ref == 'sample-0');
      expect(keys.rating, 5);
      expect(keys.flag, 'pick');
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('batch selection syncs the look while keeping each photo crop and heal dabs',
        (tester) async {
      await pumpWorkspace(tester);
      final catalog = buildPcCatalog();
      final sample0 = catalog.firstWhere((p) => p.id == 'sample-0');
      final sample1 = catalog.firstWhere((p) => p.id == 'sample-1');

      await openSection(tester, 'CROP & STRAIGHTEN');
      await tapKey(tester, 'pc-crop-rotate');
      await tapCatalogPhoto(tester, sample1.name);
      await tapKey(tester, 'pc-crop-rotate');
      await tapKey(tester, 'pc-crop-rotate');

      // One heal dab on sample-1 must survive the sync from sample-0.
      await openSection(tester, 'SPOT HEAL');
      await tapKey(tester, 'pc-heal-toggle');
      final overlay = find.byKey(const ValueKey<String>('pc-heal-overlay'));
      expect(overlay, findsOneWidget);
      await tester.tapAt(tester.getCenter(overlay));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Spots: 1'), findsOneWidget);
      await tapKey(tester, 'pc-heal-done');

      await tapCatalogPhoto(tester, sample0.name);
      final exposure = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
      expect(exposure, findsOneWidget);
      await tester.ensureVisible(exposure);
      await tester.pump(const Duration(milliseconds: 120));
      final field = find.descendant(of: exposure, matching: find.byType(TextField));
      await tester.enterText(field, '1.73');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(exposure).value, closeTo(1.73, 0.001));

      await openSection(tester, 'BATCH');
      expect(
        find.text('Ctrl+click photos in the catalog to select them for syncing or batch export.'),
        findsOneWidget,
      );
      await tapKey(tester, 'pc-tile-select-sample-1');
      expect(find.text('1 photo selected'), findsOneWidget);
      await tapKey(tester, 'pc-batch-sync');
      expect(find.text('Synced look to 1 photo'), findsOneWidget);

      await autosave(tester);
      final draft = PcProjectStore.load().first;
      final saved0 = draft.photos.firstWhere((p) => p.ref == 'sample-0');
      final saved1 = draft.photos.firstWhere((p) => p.ref == 'sample-1');
      expect(saved0.adj.exposure, closeTo(1.73, 0.001));
      expect(saved0.adj.quarterTurns, 1);
      expect(saved0.adj.spots, isEmpty);
      expect(saved1.adj.exposure, closeTo(1.73, 0.001));
      expect(saved1.adj.quarterTurns, 2);
      expect(saved1.adj.spots, hasLength(1));

      // Batch export opens the dialog for the selected photo.
      await tapKey(tester, 'pc-batch-export');
      expect(find.byKey(const ValueKey<String>('pc-batch-export-run')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-batch-choose-folder')), findsOneWidget);
      expect(find.textContaining('1 photo'), findsWidgets);
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey<String>('pc-batch-export-run')), findsNothing);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('batch export dialog writes every queued photo into the chosen folder', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final red = uniform(40, 30, 210, 40, 40);
      final blue = uniform(40, 30, 40, 40, 210);
      final a = PcPhoto(
          id: 'a', name: 'Red.jpg', bytes: Uint8List.fromList(img.encodeJpg(red, quality: 95)));
      final b = PcPhoto(
          id: 'b', name: 'Blue.jpg', bytes: Uint8List.fromList(img.encodeJpg(blue, quality: 95)));
      const bAdj = ToneAdjustments(cropX: 0.5, cropY: 0, cropW: 0.5, cropH: 1);
      final items = [
        PcBatchItem(photo: a, adj: ToneAdjustments.identity, dims: (w: 40, h: 30)),
        PcBatchItem(photo: b, adj: bAdj, dims: (w: 20, h: 30)),
      ];

      PcDesktopBridge.instance.debugSetExportFolder('C:/ZoraOut');
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: Scaffold(body: Center(child: PcBatchExportDialog(items: items))),
      ));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Batch export'), findsOneWidget);
      expect(find.textContaining('2 photos'), findsWidgets);
      expect(find.byKey(const ValueKey<String>('pc-batch-note')), findsNothing);
      expect(find.text('C:/ZoraOut'), findsNothing);
      final makeFolder = find.byKey(const ValueKey<String>('pc-batch-make-folder'));
      expect(makeFolder, findsOneWidget);
      // Opt-in export folder: unchecked and disabled without a destination.
      expect(tester.widget<Checkbox>(makeFolder).value, isFalse);
      expect(tester.widget<Checkbox>(makeFolder).onChanged, isNull);
      expect(find.text('Create a "Zora Export" folder'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey<String>('pc-batch-choose-folder')));
      await tester.tap(find.byKey(const ValueKey<String>('pc-batch-choose-folder')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('C:/ZoraOut'), findsOneWidget);
      expect(tester.widget<Checkbox>(makeFolder).value, isFalse);
      expect(tester.widget<Checkbox>(makeFolder).onChanged, isNotNull);

      await tester.tap(find.text('Original'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('First photo: 40 × 30 px'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey<String>('pc-batch-export-run')));
      await tester.tap(find.byKey(const ValueKey<String>('pc-batch-export-run')));
      for (var i = 0; i < 30 && PcDesktopBridge.instance.debugExportFiles.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      }
      await tester.pump(const Duration(milliseconds: 200));

      final files = PcDesktopBridge.instance.debugExportFiles;
      expect(files.keys.toSet(), {'Red_edit.jpg', 'Blue_edit.jpg'});
      final redOut = img.decodeJpg(base64Decode(files['Red_edit.jpg']!))!;
      expect(redOut.width, 40);
      expect(redOut.height, 30);
      expect(pxR(redOut, 20, 15), greaterThan(170));
      expect(pxB(redOut, 20, 15), lessThan(90));
      final blueOut = img.decodeJpg(base64Decode(files['Blue_edit.jpg']!))!;
      expect(blueOut.width, 20);
      expect(blueOut.height, 30);
      expect(pxB(blueOut, 10, 15), greaterThan(170));
      expect(pxR(blueOut, 10, 15), lessThan(90));
      expect(find.text('Exported 2 / 2'), findsOneWidget);
      expect(find.text('Saved to C:/ZoraOut'), findsOneWidget);
      expect(PcDesktopBridge.instance.debugExportSubfolders.values.every((s) => s.isEmpty), isTrue);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('batch export checkbox creates a Zora Export folder only when ticked', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final red = uniform(40, 30, 210, 40, 40);
      final photo = PcPhoto(
          id: 'a', name: 'Red.jpg', bytes: Uint8List.fromList(img.encodeJpg(red, quality: 95)));
      PcDesktopBridge.instance.debugSetExportFolder(r'C:\Users\Pics');
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: Scaffold(
          body: Center(
            child: PcBatchExportDialog(
              items: [PcBatchItem(photo: photo, adj: ToneAdjustments.identity, dims: (w: 40, h: 30))],
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));

      final box = find.byKey(const ValueKey<String>('pc-batch-make-folder'));
      expect(box, findsOneWidget);
      expect(tester.widget<Checkbox>(box).value, isFalse);
      expect(tester.widget<Checkbox>(box).onChanged, isNull);
      expect(find.text('Choose a destination folder first to create the export folder.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey<String>('pc-batch-choose-folder')));
      await tester.tap(find.byKey(const ValueKey<String>('pc-batch-choose-folder')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(r'C:\Users\Pics'), findsOneWidget);
      expect(find.text('Choose a destination folder first to create the export folder.'), findsNothing);

      // Ticking the box switches the destination to the export subfolder;
      // unticking it restores the plain destination folder.
      await tester.ensureVisible(box);
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.widget<Checkbox>(box).value, isTrue);
      expect(find.text(r'C:\Users\Pics\Zora Export'), findsOneWidget);
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text(r'C:\Users\Pics'), findsOneWidget);
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text(r'C:\Users\Pics\Zora Export'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey<String>('pc-batch-export-run')));
      await tester.tap(find.byKey(const ValueKey<String>('pc-batch-export-run')));
      for (var i = 0; i < 30 && PcDesktopBridge.instance.debugExportFiles.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      }
      await tester.pump(const Duration(milliseconds: 200));
      expect(PcDesktopBridge.instance.debugExportSubfolders['Red_edit.jpg'], 'Zora Export');
      expect(find.text(r'Saved to C:\Users\Pics\Zora Export'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('fader value boxes accept decimal numbers with dot or comma', (tester) async {
      await pumpWorkspace(tester);
      final exposureF = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
      final exposureField = find.descendant(of: exposureF, matching: find.byType(TextField));
      await tester.enterText(exposureField, '0.89');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(exposureF).value, closeTo(0.89, 0.0001));
      expect(tester.widget<TextField>(exposureField).controller!.text, '+0.89');

      await tester.enterText(exposureField, '-1,73');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(exposureF).value, closeTo(-1.73, 0.0001));
      expect(tester.widget<TextField>(exposureField).controller!.text, '-1.73');

      final contrastF = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Contrast');
      final contrastField = find.descendant(of: contrastF, matching: find.byType(TextField));
      await tester.enterText(contrastField, '0,89');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(contrastF).value, closeTo(0.89, 0.0001));
      expect(tester.widget<TextField>(contrastField).controller!.text, '+0.89');

      await openSection(tester, 'SPOT HEAL');
      final strengthF = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Heal strength');
      await tester.ensureVisible(strengthF);
      await tester.pump(const Duration(milliseconds: 120));
      final strengthField = find.descendant(of: strengthF, matching: find.byType(TextField));
      await tester.enterText(strengthField, '66.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.widget<PcSlider>(strengthF).value, closeTo(66.5, 0.0001));
      expect(tester.widget<TextField>(strengthField).controller!.text, '66.5');
      expect(tester.takeException(), isNull);
      await settleTimers(tester);
    });

    testWidgets('opening a bundled sample shows only samples and every preset', (tester) async {
      final jpeg = Uint8List.fromList(img.encodeJpg(uniform(80, 60, 120, 90, 60), quality: 90));
      final lib = await tester.runAsync(
        () => PhotoLibrary.instance.addBytes(jpeg, name: 'My Import.jpg', kind: 'import'),
      );
      expect(lib, isNotNull);
      await PcSettings.instance.setShowSamples(false);
      await PcSettings.instance.setShowBuiltInPresets(false);

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sample = buildPcCatalog().firstWhere((p) => p.id == 'sample-0');
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: PcWorkspace(initialPhoto: sample, showSamples: false, showBuiltInPresets: false),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text(sample.name), findsWidgets);
      expect(find.text('My Import.jpg'), findsNothing);
      expect(find.text('Golden Hour Classic'), findsOneWidget);
      expect(find.text('Built-in presets are hidden in this project.'), findsNothing);
      expect(tester.takeException(), isNull);

      await PcSettings.instance.setShowSamples(true);
      await PcSettings.instance.setShowBuiltInPresets(true);
      await settleTimers(tester);
    });

    testWidgets('clicking a sample on the start screen opens the sample-only catalog with all presets',
        (tester) async {
      final jpeg = Uint8List.fromList(img.encodeJpg(uniform(80, 60, 120, 90, 60), quality: 90));
      final lib = await tester.runAsync(
        () => PhotoLibrary.instance.addBytes(jpeg, name: 'My Import.jpg', kind: 'import'),
      );
      expect(lib, isNotNull);
      await PcSettings.instance.setShowBuiltInPresets(false);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('My Import.jpg'), findsOneWidget);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);

      await tester.tap(find.text('Golden Hour Lake.jpg').last);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('CATALOG'), findsOneWidget);
      expect(find.text('Golden Hour Lake.jpg'), findsWidgets);
      expect(find.text('My Import.jpg'), findsNothing);
      expect(find.text('Golden Hour Classic'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await PcSettings.instance.setShowBuiltInPresets(true);
      await settleTimers(tester);
    });

    test('new heal, compare, batch and detail strings are translated in Slovak and Czech', () async {
      const keys = [
        'Spot Heal', 'Heal', 'Spots', 'Heal size', 'Heal strength', 'Spot limit reached',
        'Click the photo to heal a blemish. Right-click a spot to remove it.',
        'Each dab borrows colour from the ring around it. Size and strength apply to the next dab; Undo removes dabs one by one.',
        'Compare', 'Compare before and after (C)', 'BEFORE', 'AFTER', 'Rate', 'Pick', 'Reject',
        'Batch', 'Batch export', 'Batch export…', 'Batch Export…',
        'Ctrl+click photos in the catalog to select them for syncing or batch export.',
        'Select for batch (Ctrl+click)', 'Select for batch', 'Remove from batch',
        '1 photo selected', 'photos selected', 'Sync to selected', 'Select all', 'Clear',
        'Batch export uses the', 'edited photo', 'edited photos', 'when nothing is selected.',
        "Sync copies this photo's look to the selected photos and keeps each photo's own crop.",
        'Select photos with Ctrl+click to sync', 'Adjust the current photo first', 'Synced look to',
        'Synced look', 'photo', 'photos', 'Nothing to export yet', 'Output size',
        'Output size follows each photo and its crop.', 'First photo', 'Destination',
        'Ask where to save each file', 'Choose folder…',
        'Pick a folder once and every photo lands there, or leave it empty to choose a location per photo.',
        'No folder chosen — each photo will ask where to save.',
        'Each finished file was sent to its own save dialog.', 'Saved to', 'Exported', 'Failed',
        'Exporting', 'rendered offline on this PC', 'JPEG · camera-ready', 'PNG · lossless',
        'Format', 'Quality', 'Size', 'Original', 'Crop & Straighten', 'Crop', 'Rotate 90°',
        'Aspect', 'Free', 'Drag inside the frame to move; drag corners or edges to resize.',
        'Non-destructive crop and straighten. Exports use the cropped frame.',
        'History', 'Undo', 'Redo',
        'Press Ctrl+Z to undo and Ctrl+Y to redo. Steps are kept while this project is open.',
        'Sharpening', 'Noise Reduction', 'Color Noise Reduction',
        'Zoom', 'Rotate 90° left', 'Rotate 90° right',
        'Scroll to zoom over the photo; drag outside the frame (or with the right mouse button) to pan.',
        'Luma', 'Curve presets', 'S-Curve', 'Soft', 'Punch', 'Matte', 'Lift', 'Darken',
        'Click the grid to add a point and drag it to shape the curve. Double-click a point to reset it to the diagonal, right-click a point to remove it.',
        'Create a "Zora Export" folder', 'Choose a destination folder first to create the export folder.',
      ];
      for (final k in keys) {
        expect(pcSkTranslations.containsKey(k), isTrue, reason: 'missing SK translation for "$k"');
        expect(pcCsTranslations.containsKey(k), isTrue, reason: 'missing CS translation for "$k"');
        expect(pcSkTranslations[k]!.trim(), isNotEmpty, reason: 'empty SK translation for "$k"');
        expect(pcCsTranslations[k]!.trim(), isNotEmpty, reason: 'empty CS translation for "$k"');
      }
      await PcSettings.instance.setLanguage('sk');
      expect(pcT('Spot Heal'), 'Retuš bodov');
      expect(pcT('Batch export'), 'Dávkový export');
      expect(pcT('Compare'), 'Porovnať');
      expect(pcT('BEFORE'), 'PRED');
      expect(pcT('Heal size'), 'Veľkosť retuše');
      await PcSettings.instance.setLanguage('cs');
      expect(pcT('Spot Heal'), 'Retuš bodů');
      expect(pcT('Batch export'), 'Dávkový export');
      expect(pcT('Compare'), 'Porovnat');
      expect(pcT('BEFORE'), 'PŘED');
      expect(pcT('Heal size'), 'Velikost retuše');
      await PcSettings.instance.setLanguage('en');
      expect(pcT('Spot Heal'), 'Spot Heal');
    });
  });
}
