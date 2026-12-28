import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/editing/tone_adjustments.dart';
import 'package:fotografia/core/editing/tone_processor.dart';
import 'package:fotografia/core/services/image_utils.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_models.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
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
  });

  Future<void> pumpPc(WidgetTester tester) async {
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

  Future<void> settleTimers(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 2));
  }

  test('renderToneImage grades pixels and keeps untouched pixels with identity', () {
    final src = img.Image(width: 4, height: 4);
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 4; x++) {
        img.fill(src, color: img.ColorRgb8(100, 80, 60));
      }
    }
    final same = renderToneImage(src, ToneAdjustments.identity);
    expect(same.getPixel(1, 1).r, 100);
    expect(same.getPixel(1, 1).g, 80);
    expect(same.getPixel(1, 1).b, 60);

    final brighter = renderToneImage(src, const ToneAdjustments(exposure: 1.0));
    expect(brighter.getPixel(1, 1).r, greaterThan(140));

    final darkCurve = renderToneImage(
      src,
      ToneAdjustments(curve: const [Offset(0, 0), Offset(0.5, 0.25), Offset(1, 1)]),
    );
    expect(darkCurve.getPixel(1, 1).r, lessThan(100));
  });

  test('deep pipeline applies the HSL mixer and restores the cached source', () {
    final src = img.Image(width: 8, height: 8);
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        src.setPixelRgb(x, y, 255, 0, 0);
      }
    }
    final jpeg = Uint8List.fromList(img.encodeJpg(src, quality: 95));
    final identityPts = const [
      OffsetDouble(0, 0),
      OffsetDouble(0.3, 0.3),
      OffsetDouble(0.5, 0.5),
      OffsetDouble(0.8, 0.8),
      OffsetDouble(1, 1),
    ];
    final hue = List<double>.filled(24, 0);
    hue[0] = 100; // Red channel → hue shift toward orange.
    final out1 = applyDeepPipelineSync(jpeg, identityPts, hue, 64);
    expect(out1, isNotNull);
    final im1 = img.decodeJpg(out1!)!;
    final p1 = im1.getPixel(4, 4);
    expect(p1.r, greaterThan(200));
    expect(p1.g, greaterThan(100)); // Red shifted visibly toward orange.

    // Second run reuses the cached decode: it must start from the untouched
    // red source, not from the previously graded buffer.
    final sat = List<double>.filled(24, 0);
    sat[1] = -100; // Red channel saturation down.
    final out2 = applyDeepPipelineSync(jpeg, identityPts, sat, 64);
    expect(out2, isNotNull);
    final p2 = img.decodeJpg(out2!)!.getPixel(4, 4);
    expect(p2.g, lessThan(150));
    expect(p2.b, lessThan(150));
  });

  test('catalog lists My Photos newest first, then bundled samples', () {
    final cat = buildPcCatalog();
    expect(cat.length, greaterThanOrEqualTo(4));
    final firstSample = cat.indexWhere((p) => p.isSample);
    expect(firstSample, greaterThanOrEqualTo(0));
    for (var i = 0; i < firstSample; i++) {
      expect(cat[i].isSample, isFalse);
    }
    for (var i = firstSample; i < cat.length; i++) {
      expect(cat[i].isSample, isTrue);
    }
  });

  testWidgets('desktop workspace builds at 1440x900 with catalog, presets and develop panels', (tester) async {
    await pumpPc(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('ZORA'), findsOneWidget);
    expect(find.text('CATALOG'), findsOneWidget);
    expect(find.text('HISTOGRAM'), findsOneWidget);
    expect(find.text('Golden Hour Lake.jpg'), findsWidgets);
    expect(find.text('Sunset Ember'), findsOneWidget);
    expect(find.byType(PcHistogram), findsOneWidget);
    expect(find.byType(PcSlider), findsWidgets);
    expect(find.text('EXPOSURE'), findsNothing);
    expect(find.text('Exposure'), findsOneWidget);
    await settleTimers(tester);
  });

  testWidgets('applying and resetting a preset updates the look card and preview chrome', (tester) async {
    await pumpPc(tester);
    expect(find.text('Original · no adjustments'), findsWidgets);

    await tester.tap(find.text('Sunset Ember'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('PRESET'), findsOneWidget);
    expect(find.textContaining('parameters · non-destructive'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('AFTER · EDITED'), findsOneWidget);
    expect(find.text('Original'), findsNothing);

    await tester.tap(find.text('Reset').first);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('PRESET'), findsNothing);
    expect(find.text('AFTER · EDITED'), findsNothing);
    expect(find.text('Original · no adjustments'), findsWidgets);
    expect(find.text('Adjustments reset'), findsOneWidget);
    await settleTimers(tester);
    expect(find.text('Adjustments reset'), findsNothing);
  });

  testWidgets('Before shows the original frame and toggles back', (tester) async {
    await pumpPc(tester);
    expect(find.text('BEFORE · ORIGINAL'), findsNothing);
    await tester.tap(find.text('Before'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('BEFORE · ORIGINAL'), findsOneWidget);
    await tester.tap(find.text('Before'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('BEFORE · ORIGINAL'), findsNothing);
    await settleTimers(tester);
  });

  testWidgets('tone curve section expands and dragging a point creates a custom look', (tester) async {
    await pumpPc(tester);
    await tester.tap(find.text('TONE CURVE'));
    await tester.pump(const Duration(milliseconds: 250));
    final editor = find.byType(PcCurveEditor);
    expect(editor, findsOneWidget);
    await tester.ensureVisible(editor);
    await tester.pump(const Duration(milliseconds: 150));

    final center = tester.getCenter(editor);
    await tester.dragFrom(center, const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Custom look'), findsWidgets);
    expect(find.text('Tone Curve · non-destructive'), findsWidgets);
    expect(find.text('AFTER · EDITED'), findsOneWidget);
    await settleTimers(tester);
  });

  testWidgets('color mixer updates the HSL channel and renders the look', (tester) async {
    await pumpPc(tester);
    await tester.tap(find.text('COLOR MIXER'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('RED'), findsOneWidget);

    final hueFinder = find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Hue');
    expect(hueFinder, findsWidgets);
    await tester.ensureVisible(hueFinder.first);
    await tester.pump(const Duration(milliseconds: 150));

    tester.widget<PcSlider>(hueFinder.first).onChanged(75);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.widget<PcSlider>(hueFinder.first).value, closeTo(75, 0.001));
    expect(find.text('Custom look'), findsWidgets);
    expect(find.text('AFTER · EDITED'), findsOneWidget);

    // The deep pipeline resolves asynchronously; no exception may surface.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('AFTER · EDITED'), findsOneWidget);
    await settleTimers(tester);
  });

  testWidgets('a photo filed in My Photos appears at the top of the catalog', (tester) async {
    final bytes = SamplePhotos.samples.first.bytes;
    await tester.runAsync(() async {
      await PhotoLibrary.instance.addBytes(bytes, name: 'Library Export_edit.jpg', kind: 'export');
    });
    await pumpPc(tester);
    expect(find.text('Library Export_edit.jpg'), findsWidgets);
    expect(find.text('My Photos'), findsWidgets);
    await settleTimers(tester);
    await tester.runAsync(() => PhotoLibrary.instance.clear());
  });

  test('header dimension reader matches the decoder including EXIF orientation', () async {
    final rotated = img.Image(width: 40, height: 20);
    img.fill(rotated, color: img.ColorRgb8(120, 80, 40));
    rotated.exif.imageIfd.orientation = 6;
    final jpg = Uint8List.fromList(img.encodeJpg(rotated, quality: 80));
    final ui = await decodeUiImage(jpg);
    expect(ui.width, 20);
    expect(ui.height, 40);
    ui.dispose();
    expect(readPhotoDimensions(jpg), const Size(20, 40));

    final png = Uint8List.fromList(img.encodePng(img.Image(width: 33, height: 17)));
    expect(readPhotoDimensions(png), const Size(33, 17));
    expect(readPhotoDimensions(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });

  test('identity tone render fast path matches pixels and gamma adjustments still apply', () {
    final src = img.Image(width: 24, height: 10);
    for (var y = 0; y < 10; y++) {
      for (var x = 0; x < 24; x++) {
        src.setPixelRgb(x, y, x * 10, y * 25, (x + y) * 7 % 256);
      }
    }
    final plain = img.Image.from(src);
    final idOut = renderToneImage(plain, ToneAdjustments.identity);
    expect(idOut.width, 24);
    expect(idOut.height, 10);
    for (var y = 0; y < 10; y++) {
      for (var x = 0; x < 24; x++) {
        expect(idOut.getPixel(x, y), plain.getPixel(x, y));
      }
    }
    final graded = renderToneImage(img.Image.from(src), ToneAdjustments.identity.copyWith(contrast: 30, saturation: 20));
    var diff = 0;
    for (var y = 0; y < 10; y++) {
      for (var x = 0; x < 24; x++) {
        if (graded.getPixel(x, y) != plain.getPixel(x, y)) diff++;
      }
    }
    expect(diff, greaterThan(0));
  });
}
