import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/photo_data.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/core/theme/app_theme.dart';
import 'package:fotografia/features/editing/tools/before_after_tool.dart';
import 'package:fotografia/features/editing/tools/pro_tone_tool.dart';
import 'package:fotografia/features/editing/widgets/editing_widgets.dart';
import 'package:fotografia/features/saved/saved_screen.dart';
import 'package:fotografia/shared/widgets/live_photo_player.dart';
import 'package:fotografia/shared/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _bytes(int len, int seed) =>
    Uint8List.fromList(List<int>.generate(len, (i) => (i * 31 + seed) & 0xFF));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStore.init();
    await PhotoLibrary.instance.clear();
  });

  group('PhotoLibrary', () {
    test('dedupes identical photos and keeps newest first', () async {
      final lib = PhotoLibrary.instance;
      final a = await lib.addBytes(_bytes(64, 1), name: 'first.jpg');
      final b = await lib.addBytes(_bytes(64, 2), name: 'second.jpg');
      expect(a, isNotNull);
      expect(b, isNotNull);
      expect(lib.items.map((e) => e.name).toList(), ['second.jpg', 'first.jpg']);

      // Re-adding the same bytes must not create a duplicate.
      final again = await lib.addBytes(_bytes(64, 1), name: 'first-again.jpg');
      expect(again, isNotNull);
      expect(lib.items.length, 2);
      expect(lib.items.first.name, 'first-again.jpg');
      expect(lib.items.first.bytes, _bytes(64, 1));

      final index = LocalStore.getJsonList(PhotoLibrary.kIndexKey);
      expect(index.length, 2);
      expect(index.first['name'], 'first-again.jpg');
    });

    test('stores Live Photo frames and restores them', () async {
      final lib = PhotoLibrary.instance;
      final still = _bytes(80, 7);
      final motion = [_bytes(20, 1), _bytes(20, 2), _bytes(20, 3)];
      final item = await lib.addPhoto(
        PhotoData(bytes: still, name: 'live_001.jpg', motion: motion),
        kind: 'live',
      );
      expect(item, isNotNull);
      expect(item!.isLive, isTrue);
      expect(item.kindLabel, 'LIVE');
      expect(lib.items.single.motion.length, 3);

      // A fresh load from storage must find the blob + every motion frame.
      await lib.reload();
      final restored = lib.items.single;
      expect(restored.id, item.id);
      expect(restored.isLive, isTrue);
      expect(restored.motion.length, 3);
      expect(restored.motion[1], _bytes(20, 2));
      expect(restored.bytes, still);
      final index = LocalStore.getJsonList(PhotoLibrary.kIndexKey);
      expect(index.single['frames'], 3);
      expect(index.single['kind'], 'live');
    });

    test('remove and clear delete entries', () async {
      final lib = PhotoLibrary.instance;
      final a = await lib.addBytes(_bytes(32, 3), name: 'a.jpg');
      await lib.addBytes(_bytes(32, 4), name: 'b.jpg');
      await lib.remove(a!.id);
      expect(lib.items.map((e) => e.name).toList(), ['b.jpg']);
      await lib.clear();
      expect(lib.items, isEmpty);
      expect(LocalStore.getJsonList(PhotoLibrary.kIndexKey), isEmpty);
    });
  });

  group('Before / After wipe geometry', () {
    Future<void> pumpTool(WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: BeforeAfterTool())),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('vertical wipe clips the graded top layer right of the handle', (tester) async {
      await pumpTool(tester);
      final clipFinder = find.descendant(
        of: find.byType(BeforeAfterTool),
        matching: find.byWidgetPredicate((w) => w is ClipPath && w.clipper != null),
      );
      expect(clipFinder, findsOneWidget);
      final clipper = tester.widget<ClipPath>(clipFinder).clipper!;
      final path = clipper.getClip(const Size(400, 300));
      final bounds = path.getBounds();
      expect(bounds.left, closeTo(200, 0.01));
      expect(bounds.right, closeTo(400, 0.01));
      expect(bounds.top, closeTo(0, 0.01));
      expect(bounds.bottom, closeTo(300, 0.01));

      // Drag the split to 25% and confirm the clipped region follows.
      final box = tester.getRect(find.byType(BeforeAfterTool));
      final preview = find.descendant(
        of: find.byType(BeforeAfterTool),
        matching: find.byWidgetPredicate((w) => w is ClipPath && w.clipper != null),
      );
      final rect = tester.getRect(preview);
      await tester.tapAt(Offset(rect.left + rect.width * 0.25, rect.top + rect.height * 0.5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(box.width, greaterThan(0));
      final clipper2 = tester.widget<ClipPath>(clipFinder).clipper!;
      final p2 = clipper2.getClip(const Size(400, 300)).getBounds();
      expect(p2.left / 400, closeTo(0.25, 0.02));
      expect(p2.right, closeTo(400, 0.01));
    });

    testWidgets('horizontal wipe clips below the handle and labels sit top/bottom', (tester) async {
      await pumpTool(tester);
      await tester.tap(find.text('Horizontal Wipe').first);
      await tester.pump(const Duration(milliseconds: 60));
      final clipFinder = find.descendant(
        of: find.byType(BeforeAfterTool),
        matching: find.byWidgetPredicate((w) => w is ClipPath && w.clipper != null),
      );
      final clipper = tester.widget<ClipPath>(clipFinder).clipper!;
      final b = clipper.getClip(const Size(400, 300)).getBounds();
      expect(b.top, closeTo(150, 0.01));
      expect(b.bottom, closeTo(300, 0.01));
      expect(b.left, closeTo(0, 0.01));
      expect(b.right, closeTo(400, 0.01));

      // BEFORE top-left, AFTER bottom-right.
      final before = tester.getCenter(find.text('BEFORE'));
      final after = tester.getCenter(find.text('AFTER'));
      expect(before.dx, lessThan(after.dx));
      expect(before.dy, lessThan(after.dy));
    });
  });

  group('Live Photo player', () {
    testWidgets('tap plays motion frames then returns to the still', (tester) async {
      final still = _bytes(64, 9);
      final motion = [_bytes(24, 1), _bytes(24, 2), _bytes(24, 3)];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: LivePhotoPlayer(still: still, motion: motion),
            ),
          ),
        ),
      );
      final state = tester.state<LivePhotoPlayerState>(find.byType(LivePhotoPlayer));
      expect(state.canPlay, isTrue);
      expect(state.playing, isFalse);
      expect(find.text('LIVE · TAP TO PLAY'), findsOneWidget);

      await tester.tap(find.byType(LivePhotoPlayer));
      await tester.pump();
      expect(state.playing, isTrue);
      expect(find.text('LIVE · PLAYING'), findsOneWidget);

      // Frames advance every 150 ms and the clip stops by itself.
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 200));
      expect(state.playing, isFalse);
      expect(find.text('LIVE · TAP TO PLAY'), findsOneWidget);
    });

    testWidgets('stills without motion frames do not show LIVE badge', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: LivePhotoPlayer(still: _bytes(64, 1), motion: const []),
            ),
          ),
        ),
      );
      expect(find.textContaining('LIVE'), findsNothing);
    });
  });

  group('Pro Tone Editor histogram', () {
    testWidgets('histogram overlay is live but outside the exported capture layer', (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: ProToneTool())),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 120));

      final overlay = find.byType(HistogramOverlay);
      expect(overlay, findsOneWidget);
      final overlayWidget = tester.widget<HistogramOverlay>(overlay);
      // The graph has real data sampled from the rendered preview (not empty).
      expect(overlayWidget.data.peak, greaterThan(0));

      // The capture boundary (the RepaintBoundary owning the export key)
      // must exist but never contain the histogram overlay.
      final captureBoundaries = find.descendant(
        of: find.byType(ProToneTool),
        matching: find.byWidgetPredicate((w) => w is RepaintBoundary && w.key is GlobalKey),
      );
      expect(captureBoundaries, findsWidgets);
      for (final b in captureBoundaries.evaluate()) {
        final ancestor = find.ancestor(of: overlay, matching: find.byWidget(b.widget));
        expect(ancestor, findsNothing, reason: 'HistogramOverlay must stay outside the capture RepaintBoundary');
      }
      // Defaults: histogram switched on.
      expect(find.text('Histogram on'), findsOneWidget);
    });

    testWidgets('editing auto-saves the latest edited result into My Photos', (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: ProToneTool())),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump(const Duration(milliseconds: 120));

      Future<void> setExposure(double v) async {
        final slider = tester.widget<ParamSlider>(
          find.byWidgetPredicate((w) => w is ParamSlider && w.label == 'Exposure'),
        );
        slider.onChanged(v);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 1500));
        for (var i = 0; i < 15; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      await setExposure(0.8);
      final first = PhotoLibrary.instance.items.where((e) => e.kind == 'edit').toList();
      expect(first, hasLength(1));
      expect(first.first.name, endsWith('_edit.png'));
      expect(first.first.kindLabel, 'EDITED');
      expect(first.first.isEdited, isTrue);

      // A second edit replaces the previous snapshot instead of piling up.
      await setExposure(-0.6);
      final second = PhotoLibrary.instance.items.where((e) => e.kind == 'edit').toList();
      expect(second, hasLength(1));
      expect(second.first.id, isNot(first.first.id));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('Saved & Presets – My Photos', () {
    testWidgets('shows auto-saved photos with their badges', (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await PhotoLibrary.instance.addBytes(_bytes(96, 1), name: 'graded_export.png', kind: 'export');
        await PhotoLibrary.instance.addPhoto(
          PhotoData(bytes: _bytes(96, 2), name: 'live_001.jpg', motion: [_bytes(20, 5), _bytes(20, 6)]),
          kind: 'live',
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: SavedScreen())),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('MY PHOTOS'), findsOneWidget);
      expect(find.text('graded_export.png'), findsOneWidget);
      expect(find.text('live_001.jpg'), findsOneWidget);
      expect(find.text('EDITED'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);

      // A Live Photo tile opens the player; tap closes / replays in dialog.
      await tester.tap(find.text('live_001.jpg'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('LIVE PHOTO'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
