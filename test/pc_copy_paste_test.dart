import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_desktop_bridge.dart';
import 'package:fotografia/features/pc/pc_layout.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_updates.dart';
import 'package:fotografia/features/pc/pc_widgets.dart';
import 'package:fotografia/features/pc/pc_workspace.dart';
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
    PcLayout.debugOverrideMobile = null;
    await PcSettings.instance.setLanguage('en');
    await PcSettings.instance.setShowStartOnLaunch(false);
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
    PcLayout.debugOverrideMobile = null;
    PcUpdates.instance.debugReset();
    PcDesktopBridge.instance.debugReset();
  });

  void setView(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 450)));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 150));
  }

  Future<void> pumpWorkspace(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await settle(tester);
  }

  Finder exposureSlider() => find.byWidgetPredicate((w) => w is PcSlider && w.label == 'Exposure');
  Finder exposureField() => find.descendant(of: exposureSlider(), matching: find.byType(TextField));

  Future<void> typeExposure(WidgetTester tester, String value) async {
    await tester.enterText(exposureField(), value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 200));
  }

  double exposureValue(WidgetTester tester) => tester.widget<PcSlider>(exposureSlider()).value;

  Future<void> openFileMenu(WidgetTester tester) async {
    await tester.tap(find.text('File'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pickMenu(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> selectSample(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).last);
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);
  }

  testWidgets('desktop: copy adjustments from one photo and paste onto another, with undo', (tester) async {
    setView(tester, const Size(1440, 900));
    await pumpWorkspace(tester);

    await typeExposure(tester, '1.5');
    expect(exposureValue(tester), closeTo(1.5, 0.001));

    await openFileMenu(tester);
    expect(find.text('Copy adjustments'), findsOneWidget);
    await pickMenu(tester, 'Copy adjustments');
    expect(find.text('Adjustments copied'), findsOneWidget);

    await selectSample(tester, 'Milky Way Night.jpg');
    expect(exposureValue(tester), closeTo(0, 0.001));

    await openFileMenu(tester);
    await pickMenu(tester, 'Paste adjustments');
    expect(find.text('Adjustments pasted'), findsOneWidget);
    expect(exposureValue(tester), closeTo(1.5, 0.001));

    // Paste is one undoable history step.
    await openFileMenu(tester);
    await pickMenu(tester, 'Undo');
    await tester.pump(const Duration(milliseconds: 400));
    expect(exposureValue(tester), closeTo(0, 0.001));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('desktop: Ctrl+Shift+C / Ctrl+Shift+V copy and paste the look', (tester) async {
    setView(tester, const Size(1440, 900));
    await pumpWorkspace(tester);

    await typeExposure(tester, '0.7');
    expect(exposureValue(tester), closeTo(0.7, 0.001));

    // Move focus out of the slider's value box onto the workspace shortcuts.
    Focus.of(tester.element(find.byType(LayoutBuilder).first)).requestFocus();
    await tester.pump();

    Future<void> chord(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 200));
    }

    await chord(LogicalKeyboardKey.keyC);
    expect(find.text('Adjustments copied'), findsOneWidget);

    await selectSample(tester, 'Milky Way Night.jpg');
    expect(exposureValue(tester), closeTo(0, 0.001));

    await chord(LogicalKeyboardKey.keyV);
    expect(find.text('Adjustments pasted'), findsOneWidget);
    expect(exposureValue(tester), closeTo(0.7, 0.001));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('right-clicking a catalog photo offers copy/paste adjustments', (tester) async {
    setView(tester, const Size(1440, 900));
    await pumpWorkspace(tester);

    // Give the active photo an edit, then right-click the catalog rows.
    await typeExposure(tester, '0.8');
    expect(exposureValue(tester), closeTo(0.8, 0.001));

    Future<void> rightClickFinder(Finder finder) async {
      await tester.tap(finder, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 450));
    }

    await rightClickFinder(find.byKey(const ValueKey<String>('pc-catalog-tile-sample-0')));
    expect(find.text('Copy adjustments'), findsOneWidget);
    await pickMenu(tester, 'Copy adjustments');
    expect(find.text('Adjustments copied'), findsOneWidget);

    await rightClickFinder(find.byKey(const ValueKey<String>('pc-catalog-tile-sample-1')));
    expect(find.text('Paste adjustments'), findsOneWidget);
    await pickMenu(tester, 'Paste adjustments');
    expect(find.text('Adjustments pasted'), findsOneWidget);
    // Paste onto the catalog photo applies the look to that photo directly.
    await selectSample(tester, 'Milky Way Night.jpg');
    expect(exposureValue(tester), closeTo(0.8, 0.001));

    // The large preview offers the same copy/paste menu on right-click.
    await rightClickFinder(find.byType(InteractiveViewer).first);
    expect(find.text('Copy adjustments'), findsOneWidget);
    await pickMenu(tester, 'Copy adjustments');
    expect(find.text('Adjustments copied'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Android phone: copy/paste adjustments via the File menu and tabs', (tester) async {
    PcLayout.debugOverrideMobile = true;
    setView(tester, const Size(390, 844));
    await pumpWorkspace(tester);

    // Edit the first photo in the Adjust panel.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')));
    await tester.pump();
    await typeExposure(tester, '1.2');
    expect(exposureValue(tester), closeTo(1.2, 0.001));

    // File icon menu → Copy adjustments.
    await tester.tap(find.byTooltip('File'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 400));
    await pickMenu(tester, 'Copy adjustments');
    expect(find.text('Adjustments copied'), findsOneWidget);

    // Switch to another photo in the Photos tab.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-photos')));
    await tester.pump();
    await selectSample(tester, 'Milky Way Night.jpg');

    // File icon menu → Paste adjustments.
    await tester.tap(find.byTooltip('File'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 400));
    await pickMenu(tester, 'Paste adjustments');
    expect(find.text('Adjustments pasted'), findsOneWidget);

    // Open Adjust to confirm the pasted exposure.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')));
    await tester.pump();
    expect(exposureValue(tester), closeTo(1.2, 0.001));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('new copy/paste strings exist in Slovak and Czech', (tester) async {
    await PcSettings.instance.setLanguage('sk');
    expect(pcT('Copy adjustments'), 'Kopírovať úpravy');
    expect(pcT('Paste adjustments'), 'Vložiť úpravy');
    expect(pcT('Adjustments copied'), 'Úpravy skopírované');
    expect(pcT('Adjustments pasted'), 'Úpravy vložené');
    await PcSettings.instance.setLanguage('cs');
    expect(pcT('Copy adjustments'), 'Kopírovat úpravy');
    expect(pcT('Paste adjustments'), 'Vložit úpravy');
    expect(pcT('Adjustments copied'), 'Úpravy zkopírovány');
    expect(pcT('Adjustments pasted'), 'Úpravy vloženy');
    await PcSettings.instance.setLanguage('en');
  });
}
