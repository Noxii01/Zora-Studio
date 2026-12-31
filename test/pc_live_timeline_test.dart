import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/editing/tone_adjustments.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_layout.dart';
import 'package:fotografia/features/pc/pc_live_export.dart';
import 'package:fotografia/features/pc/pc_live_timeline.dart';
import 'package:fotografia/features/pc/pc_models.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_start_screen.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_workspace.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _jpeg(int r, int g, int b) {
  final im = img.Image(width: 32, height: 24);
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      im.setPixelRgb(x, y, r, g, b);
    }
  }
  return img.encodeJpg(im, quality: 82);
}

PcPhoto _livePhoto() => PcPhoto(
      id: 'live-1',
      name: 'live_001.jpg',
      bytes: _jpeg(180, 140, 90),
      motion: [_jpeg(100, 120, 160), _jpeg(120, 100, 150), _jpeg(90, 160, 120), _jpeg(160, 120, 90)],
      kind: 'live',
    );

PcPhoto _stillPhoto() => PcPhoto(
      id: 'still-1',
      name: 'still.jpg',
      bytes: _jpeg(120, 120, 120),
    );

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
    PcLayout.debugOverrideMobile = null;
    await PcProjectStore.clear();
  });

  tearDown(() {
    PcLayout.debugOverrideMobile = null;
  });

  group('PcLiveTimeline model', () {
    test('starts on the middle cover frame with all frames included', () {
      final tl = PcLiveTimeline.initial(5);
      expect(tl.frames.length, 5);
      expect(tl.activeCount, 5);
      expect(tl.keySource, 2);
      expect(tl.isDefault, isTrue);
      expect(tl.totalMs, 5 * kPcLiveDefaultDurationMs);
      expect(tl.playbackOrder.first.source, 2);
      expect(tl.playbackOrder.map((f) => f.source).toList(), [2, 3, 4, 0, 1]);
    });

    test('trim, duration, move and cover edits are non-destructive and resettable', () {
      var tl = PcLiveTimeline.initial(4);
      tl = tl.setEnabled(1, false);
      expect(tl.activeCount, 3);
      expect(tl.playbackOrder.any((f) => f.source == 1), isFalse);
      expect(tl.isDefault, isFalse);

      // The last included frame can never be trimmed away.
      var single = PcLiveTimeline.initial(2);
      single = single.setEnabled(0, false);
      expect(single.activeCount, 1);
      final stuck = single.setEnabled(1, false);
      expect(stuck.activeCount, 1);
      expect(stuck.frames[1].enabled, isTrue);

      tl = tl.setDuration(2, 9999);
      expect(tl.frameOf(2)!.durationMs, kPcLiveMaxDurationMs);
      tl = tl.setDuration(2, 1);
      expect(tl.frameOf(2)!.durationMs, kPcLiveMinDurationMs);

      tl = tl.move(3, -1);
      expect(tl.frames.map((f) => f.source).toList(), [0, 1, 3, 2]);

      tl = tl.setKey(3);
      expect(tl.keySource, 3);
      expect(tl.playbackOrder.first.source, 3);
      expect(tl.isDefault, isFalse);

      // Trimming the cover falls back to the first included frame.
      final noCover = tl.setEnabled(3, false);
      expect(noCover.keyEffective, isNot(3));
      expect(noCover.frameOf(noCover.keyEffective)!.enabled, isTrue);

      final reset = tl.reset();
      expect(reset.isDefault, isTrue);
      expect(reset.frames.map((f) => f.source).toList(), [0, 1, 2, 3]);
    });

    test('round-trips through JSON and keeps every captured frame reachable', () {
      var tl = PcLiveTimeline.initial(4);
      tl = tl.setDuration(0, 240);
      tl = tl.setEnabled(1, false);
      tl = tl.move(0, 1);
      tl = tl.setKey(2);
      final back = PcLiveTimeline.fromJson(tl.toJson(), frameCount: 4);
      expect(back.signature, tl.signature);
      expect(back.keySource, 2);
      expect(back.frameOf(0)!.durationMs, 240);
      expect(back.frameOf(1)!.enabled, isFalse);

      // Legacy/corrupt payloads fall back to the default timeline.
      expect(PcLiveTimeline.fromJson('nope', frameCount: 3).isDefault, isTrue);
      final sparse = PcLiveTimeline.fromJson({
        'key': 0,
        'frames': [
          [2, 100, 1],
        ],
      }, frameCount: 3);
      expect(sparse.frames.length, 3);
      expect(sparse.frames.first.durationMs, 100);
      expect(sparse.frames.map((f) => f.source).toSet(), {0, 1, 2});
    });

    test('project draft persists timeline edits and the Live Photo switch', () {
      var tl = PcLiveTimeline.initial(3);
      tl = tl.setDuration(1, 300);
      tl = tl.setEnabled(0, false);
      final draft = PcProjectDraft(
        id: 'p-live',
        name: 'Live project',
        updated: 123,
        activeRef: 'live-1',
        livePhoto: false,
        photos: [
          PcProjectPhoto(
            ref: 'live-1',
            name: 'live_001.jpg',
            adj: ToneAdjustments.identity,
            timeline: tl,
          ),
        ],
      );
      final raw = draft.toJson();
      expect(raw['livePhoto'], isFalse);
      final back = PcProjectDraft.fromJson(raw)!;
      expect(back.livePhoto, isFalse);
      expect(back.photos.single.timeline, isNotNull);
      expect(back.photos.single.timeline!.signature, tl.signature);

      // Default timelines are not written to keep drafts small.
      final plain = PcProjectDraft(
        id: 'p-still',
        name: 'Still',
        updated: 1,
        photos: [
          PcProjectPhoto(
            ref: 'still-1',
            name: 'still.jpg',
            adj: ToneAdjustments.identity,
            timeline: PcLiveTimeline.initial(3),
          ),
        ],
      );
      expect((plain.toJson()['photos'] as List).single['timeline'], isNull);
      expect(PcProjectDraft.fromJson(plain.toJson())!.livePhoto, isTrue);
    });
  });

  group('Live Photo export', () {
    test('renders an animated GIF with the timeline durations', () async {
      final frames = [_jpeg(180, 80, 60), _jpeg(60, 150, 90), _jpeg(70, 90, 170)];
      final bytes = await renderPcLiveGif(
        frames: frames,
        durationsMs: const [80, 160, 240],
        adj: ToneAdjustments.identity,
        longEdge: 64,
      );
      expect(bytes, isNotNull);
      final out = bytes!;
      expect(out.length, greaterThan(30));
      expect(String.fromCharCodes(out.sublist(0, 4)), 'GIF8');
      final decoded = img.decodeGif(out);
      expect(decoded, isNotNull);
      expect(decoded!.numFrames, 3);
    });
  });

  group('Live Photo workspace', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 150));
    }

    Future<void> pumpWorkspace(WidgetTester tester, PcPhoto photo, {bool? livePhoto}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: PcWorkspace(initialPhoto: photo, livePhoto: livePhoto),
      ));
      await settle(tester);
    }

    testWidgets('timeline panel appears for a live photo and edits drive the canvas and draft', (tester) async {
      await pumpWorkspace(tester, _livePhoto());
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-live-play')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-live-frame-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-live-frame-3')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-live-canvas-chip')), findsNothing);

      // Selecting a frame previews it on the canvas (graded via the matrix).
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-frame-0')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('pc-live-canvas-chip')), findsOneWidget);
      expect(find.text('LIVE · 1/4'), findsOneWidget);

      // Playback advances the shown frame; pausing keeps the current one.
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-play')));
      await tester.pump();
      expect(find.text('Pause'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-play')));
      await tester.pump();
      expect(find.text('Play'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pc-live-canvas-chip')), findsOneWidget);

      // The still button switches the canvas back to the original frame.
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-still')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('pc-live-canvas-chip')), findsNothing);

      // Trim the selected frame and make another one the cover.
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-frame-2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-toggle-enabled')));
      await tester.pump();
      expect(find.textContaining('3 / 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-cover')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsOneWidget);

      // Timeline edits autosave into the draft with the live flag.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 150));
      final drafts = PcProjectStore.load();
      expect(drafts, isNotEmpty);
      final saved = drafts.first;
      expect(saved.livePhoto, isTrue);
      final item = saved.photos.first;
      expect(item.timeline, isNotNull);
      expect(item.timeline!.signature, isNot(PcLiveTimeline.initial(4).signature));

      // Reset restores the default timeline.
      await tester.tap(find.byKey(const ValueKey<String>('pc-live-reset')));
      await tester.pump();
      expect(find.textContaining('4 / 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ordinary still photos never show the timeline panel', (tester) async {
      await pumpWorkspace(tester, _stillPhoto(), livePhoto: true);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsNothing);
      expect(find.byKey(const ValueKey<String>('pc-live-play')), findsNothing);
      expect(find.text('LIVE PHOTO TIMELINE'), findsNothing);
      // The rest of the editor works as before.
      expect(find.text('Exposure'), findsOneWidget);
    });

    testWidgets('turning Live Photo off in New Project hides the timeline for live photos', (tester) async {
      await pumpWorkspace(tester, _livePhoto(), livePhoto: false);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsNothing);
      expect(find.byKey(const ValueKey<String>('pc-live-play')), findsNothing);
      expect(find.text('Exposure'), findsOneWidget);
    });

    testWidgets('phones get a dedicated Live tab only for live photos', (tester) async {
      PcLayout.debugOverrideMobile = true;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        theme: buildPcTheme(),
        home: PcWorkspace(initialPhoto: _livePhoto(), livePhoto: true),
      ));
      await settle(tester);
      expect(find.byKey(const ValueKey<String>('pc-mobile-tab-live')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-live')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        theme: buildPcTheme(),
        home: PcWorkspace(initialPhoto: _stillPhoto(), livePhoto: true),
      ));
      await settle(tester);
      expect(find.byKey(const ValueKey<String>('pc-mobile-tab-live')), findsNothing);
      expect(find.byKey(const ValueKey<String>('pc-live-strip')), findsNothing);
    });

    testWidgets('New Project dialog offers the Live Photo switch, checked by default', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        theme: buildPcTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(context: context, builder: (_) => const PcNewProjectDialog()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Live Photo'), findsOneWidget);
      expect(find.text('Show the motion timeline for live photos in the editor.'), findsOneWidget);

      // All three project switches start checked.
      expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(3));
      await tester.tap(find.text('Live Photo'));
      await tester.pump();
      expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(2));
      await tester.tap(find.text('Live Photo'));
      await tester.pump();
      expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(3));

      const result = PcNewProjectResult(name: 'Test', photos: []);
      expect(result.livePhoto, isTrue);
      expect(const PcNewProjectResult(name: 'Test', photos: [], livePhoto: false).livePhoto, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
