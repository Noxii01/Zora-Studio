import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/photo_data.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_layout.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_start_screen.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_workspace.dart';
import 'package:fotografia/shared/widgets/camera_screen.dart';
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

class _FakeCameraDriver extends CameraDriver {
  _FakeCameraDriver({
    required this.nextStill,
    required this.nextLive,
    this.failOpen = false,
    this.failCapture = false,
    this.liveGate = false,
  });

  final PhotoData nextStill;
  final PhotoData nextLive;
  bool failOpen;
  bool failCapture;
  final String failMessage =
      'Camera permission is required. Allow camera access in Settings and try again.';
  bool liveGate;

  @override
  bool canSwitch = true;

  @override
  bool isFront = false;

  @override
  int flashMode = 0;

  @override
  CameraMode mode = CameraMode.photo;

  @override
  bool starting = false;

  @override
  bool ready = false;

  @override
  String? error;

  Completer<PhotoData?>? gate;
  void Function(int)? _progress;
  int openCalls = 0;
  int closeCalls = 0;
  int resumeCalls = 0;
  int suspendCalls = 0;
  int switchModeCalls = 0;
  int switchCameraCalls = 0;
  int flashCycles = 0;
  int stillCaptures = 0;
  int liveCaptures = 0;

  @override
  Widget buildPreview(BuildContext context) {
    return Container(
      key: const ValueKey<String>('fake-camera-preview'),
      color: const Color(0xFF203040),
    );
  }

  void _notify() => notifyListeners();

  @override
  Future<void> open({required CameraMode mode}) async {
    openCalls++;
    this.mode = mode;
    ready = !failOpen;
    error = failOpen ? failMessage : null;
    starting = false;
    _notify();
  }

  @override
  Future<void> switchMode(CameraMode mode) async {
    if (this.mode == mode) return;
    switchModeCalls++;
    this.mode = mode;
    _notify();
  }

  @override
  Future<void> switchCamera() async {
    if (!canSwitch) return;
    switchCameraCalls++;
    isFront = !isFront;
    _notify();
  }

  @override
  Future<void> cycleFlash() async {
    flashCycles++;
    flashMode = (flashMode + 1) % 3;
    _notify();
  }

  @override
  Future<PhotoData?> captureStill() async {
    stillCaptures++;
    if (failCapture) return null;
    return nextStill;
  }

  @override
  Future<PhotoData?> captureLive({void Function(int frames)? onProgress}) async {
    liveCaptures++;
    if (failCapture) return null;
    _progress = onProgress;
    onProgress?.call(2);
    final g = gate;
    if (g != null) return g.future;
    onProgress?.call(nextLive.motion.length);
    return nextLive;
  }

  void emitProgress(int frames) => _progress?.call(frames);

  @override
  Future<void> suspend() async {
    suspendCalls++;
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
  }

  @override
  Future<void> close() async {
    closeCalls++;
  }
}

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
    debugInAppCameraSupported = null;
    debugInAppCameraDriverFactory = null;
    PcLayout.debugOverrideMobile = null;
    await PcSettings.instance.setLanguage('en');
    await PcSettings.instance.setShowStartOnLaunch(true);
    await PcSettings.instance.setShowSamples(true);
    await PcSettings.instance.setShowBuiltInPresets(true);
    await PcSettings.instance.restoreSamples();
    await PhotoLibrary.instance.clear();
    await PcProjectStore.clear();
  });

  tearDown(() {
    debugInAppCameraSupported = null;
    debugInAppCameraDriverFactory = null;
    PcLayout.debugOverrideMobile = null;
  });

  PhotoData still([String name = 'Photo test.jpg']) =>
      PhotoData(bytes: _jpeg(180, 120, 80), name: name);

  PhotoData live([String name = 'Live test.jpg']) => PhotoData(
        bytes: _jpeg(180, 120, 80),
        name: name,
        motion: [_jpeg(180, 80, 60), _jpeg(60, 150, 90), _jpeg(70, 90, 170)],
      );

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Drives the real async photo-library writes (file/base64 storage) while
  /// pumping frames until [condition] is true.
  Future<void> pumpUntil(WidgetTester tester, bool Function() condition, {int max = 60}) async {
    for (var i = 0; i < max && !condition(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('in-app camera shows the viewfinder, shoots a still, reviews, retakes and returns it', (tester) async {
    final fake = _FakeCameraDriver(nextStill: still(), nextLive: live());
    PhotoData? returned;
    var completed = false;

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey<String>('open-camera'),
              onPressed: () async {
                returned = await showInAppCamera(context, initialMode: CameraMode.photo, driver: fake);
                completed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey<String>('open-camera')));
    await tester.pumpAndSettle();

    expect(fake.openCalls, 1);
    expect(fake.mode, CameraMode.photo);
    expect(find.byKey(const ValueKey<String>('camera-viewfinder')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fake-camera-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-shutter')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-mode-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-mode-live')), findsOneWidget);
    expect(find.text('Single still photo'), findsOneWidget);

    // Flash cycles off → auto → on and the flip button switches lenses.
    await tester.tap(find.byKey(const ValueKey<String>('camera-flash')));
    await tester.pump();
    expect(fake.flashMode, 1);
    expect(find.byTooltip('Flash auto'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('camera-flash')));
    await tester.pump();
    expect(fake.flashMode, 2);
    await tester.tap(find.byKey(const ValueKey<String>('camera-flash')));
    await tester.pump();
    expect(fake.flashMode, 0);
    expect(fake.flashCycles, 3);

    await tester.tap(find.byKey(const ValueKey<String>('camera-flip')));
    await tester.pump();
    expect(fake.switchCameraCalls, 1);
    expect(fake.isFront, isTrue);

    // Shutter takes one classic still and shows the review screen.
    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pumpAndSettle();
    expect(fake.stillCaptures, 1);
    expect(find.byKey(const ValueKey<String>('camera-review')), findsOneWidget);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-retake')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-use')), findsOneWidget);
    expect(completed, isFalse);

    // Retake goes back to the live viewfinder without closing the camera.
    await tester.tap(find.byKey(const ValueKey<String>('camera-retake')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('camera-review')), findsNothing);
    expect(find.byKey(const ValueKey<String>('fake-camera-preview')), findsOneWidget);
    expect(fake.resumeCalls, 1);

    // Capture again and keep the photo: the screen closes with the JPEG.
    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('camera-use')));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(returned, isNotNull);
    expect(returned!.isLive, isFalse);
    expect(returned!.name, 'Photo test.jpg');
    expect(returned!.bytes, still().bytes);
    expect(fake.closeCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Live mode records a motion burst with progress and returns a Live Photo', (tester) async {
    final fake = _FakeCameraDriver(nextStill: still(), nextLive: live(), liveGate: true);
    final g = Completer<PhotoData?>();
    fake.gate = g;
    PhotoData? returned;

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                returned = await showInAppCamera(context, initialMode: CameraMode.photo, driver: fake);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('camera-mode-live')));
    await tester.pumpAndSettle();
    expect(fake.mode, CameraMode.live);
    expect(fake.switchModeCalls, 1);
    expect(find.text('Live Photo · short motion burst'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pump();
    // While the burst is running a progress overlay counts captured frames.
    expect(find.byKey(const ValueKey<String>('camera-progress')), findsOneWidget);
    expect(find.text('Recording Live Photo…'), findsOneWidget);
    expect(find.text('2 / 7'), findsOneWidget);
    fake.emitProgress(5);
    await tester.pump();
    expect(find.text('5 / 7'), findsOneWidget);

    g.complete(fake.nextLive);
    await tester.pumpAndSettle();
    expect(fake.liveCaptures, 1);
    expect(find.byKey(const ValueKey<String>('camera-review')), findsOneWidget);
    expect(find.text('Live Photo · 3 frames'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('camera-use')));
    await tester.pumpAndSettle();
    expect(returned, isNotNull);
    expect(returned!.isLive, isTrue);
    expect(returned!.motion.length, 3);
    expect(returned!.name, 'Live test.jpg');
    expect(tester.takeException(), isNull);
  });

  testWidgets('camera errors show a retry screen and failed captures keep the viewfinder open', (tester) async {
    final fake = _FakeCameraDriver(nextStill: still(), nextLive: live(), failOpen: true, failCapture: true);
    PhotoData? returned;
    var completed = false;

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                returned = await showInAppCamera(context, initialMode: CameraMode.photo, driver: fake);
                completed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Camera unavailable'), findsOneWidget);
    expect(find.text(fake.failMessage), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('camera-retry')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fake-camera-preview')), findsNothing);

    // Permission granted / issue resolved: retry starts the camera.
    fake.failOpen = false;
    await tester.tap(find.byKey(const ValueKey<String>('camera-retry')));
    await tester.pumpAndSettle();
    expect(fake.openCalls, 2);
    expect(find.byKey(const ValueKey<String>('fake-camera-preview')), findsOneWidget);
    expect(find.text('Camera unavailable'), findsNothing);

    // A failed capture shows a message and still allows another try.
    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('camera-review')), findsNothing);
    expect(find.text('Capture failed. Please try again.'), findsOneWidget);
    fake.failCapture = false;
    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('camera-review')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('camera-review-close')));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(returned, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('New Project camera button opens the in-app camera, saves to My Photos and follows the Live Photo switch', (tester) async {
    debugInAppCameraSupported = true;
    final fake = _FakeCameraDriver(nextStill: still(), nextLive: live());
    debugInAppCameraDriverFactory = () => fake;
    PcNewProjectResult? result;

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showDialog<PcNewProjectResult>(
                  context: context,
                  builder: (_) => const PcNewProjectDialog(),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The camera button replaces the old headless Live Photo button and sits
    // beside the My Photos picker when the device can use the camera.
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('My Photos'), findsOneWidget);
    expect(find.text('Capture Live Photo'), findsNothing);

    // Turn Live Photo off: the camera starts in classic Photo mode.
    await tester.tap(find.text('Live Photo'));
    await tester.pump();
    expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(2));

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(find.byType(CameraCaptureView), findsOneWidget);
    expect(fake.mode, CameraMode.photo);

    // Switching to Live in the camera and keeping the capture turns the
    // project's Live Photo option back on.
    await tester.tap(find.byKey(const ValueKey<String>('camera-mode-live')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pumpAndSettle();
    expect(find.text('Live Photo · 3 frames'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('camera-use')));
    await tester.pumpAndSettle();
    await pumpUntil(tester, () => tester.any(find.text('Live test.jpg')));

    // Back on the dialog: the capture is listed, saved in My Photos and the
    // Live Photo switch is back on.
    expect(find.byType(PcNewProjectDialog), findsOneWidget);
    expect(find.text('Live test.jpg'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(3));
    final saved = PhotoLibrary.instance.items;
    expect(saved.length, 1);
    expect(saved.first.isLive, isTrue);

    await tester.tap(find.text('Create project'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.livePhoto, isTrue);
    expect(result!.photos.single.isLive, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workspace camera button opens the viewfinder, files the capture in My Photos and shows it', (tester) async {
    debugInAppCameraSupported = true;
    final fake = _FakeCameraDriver(nextStill: still(), nextLive: live());
    debugInAppCameraDriverFactory = () => fake;

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await settle(tester);
    expect(tester.takeException(), isNull);

    final cameraButton = find.byKey(const ValueKey<String>('pc-catalog-camera'));
    expect(cameraButton, findsOneWidget);
    await tester.tap(cameraButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(CameraCaptureView), findsOneWidget);
    // The workspace starts with Live Photo enabled, so the camera opens live.
    expect(fake.mode, CameraMode.live);

    await tester.tap(find.byKey(const ValueKey<String>('camera-shutter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey<String>('camera-review')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('camera-use')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await pumpUntil(
      tester,
      () =>
          PhotoLibrary.instance.items.isNotEmpty &&
          tester.any(find.byKey(ValueKey<String>('pc-catalog-tile-lib-${PhotoLibrary.instance.items.first.id}'))),
    );

    final saved = PhotoLibrary.instance.items;
    expect(saved.length, 1);
    expect(saved.first.isLive, isTrue);
    expect(saved.first.name, 'Live test.jpg');
    expect(find.byKey(const ValueKey<String>('camera-review')), findsNothing);
    // The fresh capture is selected at the top of the catalog and announced.
    expect(find.byKey(ValueKey<String>('pc-catalog-tile-lib-${saved.first.id}')), findsOneWidget);
    await pumpUntil(tester, () => tester.any(find.text('Live Photo saved to My Photos')));
    expect(find.text('Live Photo saved to My Photos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('camera strings are translated in Slovak and Czech', () async {
    await PcSettings.instance.setLanguage('sk');
    expect(pcT('Camera'), 'Fotoaparát');
    expect(pcT('Camera…'), 'Fotoaparát…');
    expect(pcT('Retake'), 'Znova nasnímať');
    expect(pcT('Use photo'), 'Použiť fotku');
    expect(pcT('Flash auto'), 'Blesk automaticky');
    expect(pcT('Live Photo · short motion burst'), 'Live Photo · krátky pohybový záber');

    await PcSettings.instance.setLanguage('cs');
    expect(pcT('Camera'), 'Fotoaparát');
    expect(pcT('Retake'), 'Znovu nasnímat');
    expect(pcT('Use photo'), 'Použít fotku');
    expect(pcT('Flip camera'), 'Otočit fotoaparát');
    expect(pcT('Live Photo saved to My Photos'), 'Live Photo uložena do Moje fotky');
  });
}
