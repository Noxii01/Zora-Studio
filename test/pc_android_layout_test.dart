import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/editing/tone_adjustments.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_batch_dialog.dart';
import 'package:fotografia/features/pc/pc_desktop_bridge.dart';
import 'package:fotografia/features/pc/pc_export_dialog.dart';
import 'package:fotografia/features/pc/pc_layout.dart';
import 'package:fotografia/features/pc/pc_models.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_start_screen.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_updates.dart';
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
    PcLayout.debugOverrideMobile = true;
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
    PcLayout.debugOverrideMobile = null;
    PcUpdates.instance.debugReset();
    PcDesktopBridge.instance.debugReset();
  });

  void phone(WidgetTester tester, {Size size = const Size(390, 844)}) {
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

  testWidgets('Android start screen uses the stacked touch layout', (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: PcStartScreen(
        onNewProject: () {},
        onOpenPhoto: (_) {},
        onResumeDraft: (_) {},
        onAbout: () {},
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('pc-mobile-home-scroll')), findsOneWidget);
    expect(find.text('Welcome to Zora Studio'), findsOneWidget);
    expect(find.text('New Project'), findsOneWidget);
    expect(find.text('Recent photos'), findsOneWidget);

    // The samples, tips and language switch live further down the same scroll.
    await tester.scrollUntilVisible(find.text('Quick start'.toUpperCase()), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Quick start'.toUpperCase()), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Čeština'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Slovenčina'));
    await tester.pump();
    expect(PcSettings.instance.language, 'sk');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android workspace opens Photos, Presets and Adjust panels from the bottom tabs', (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await settle(tester);
    expect(tester.takeException(), isNull);

    // Touch chrome: compact header + three bottom tabs, no desktop panes.
    expect(find.byKey(const ValueKey<String>('pc-mobile-tab-photos')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pc-mobile-tab-presets')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')), findsOneWidget);
    expect(find.text('LIGHT'), findsNothing);

    // Adjust panel exposes the same Lightroom-style sections.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')));
    await tester.pump();
    expect(find.text('Exposure'), findsOneWidget);
    expect(find.text('Contrast'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping the active tab collapses the panel again.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')));
    await tester.pump();
    expect(find.text('Exposure'), findsNothing);

    // Photos and Presets reuse the desktop panel content.
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-photos')));
    await tester.pump();
    expect(find.text('CATALOG'), findsOneWidget);
    expect(find.textContaining('PHOTOS'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-presets')));
    await tester.pump();
    expect(find.text('PRESETS'), findsWidgets);
    expect(find.text('GOLDEN HOUR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android landscape workspace docks the Adjust panel beside the photo', (tester) async {
    phone(tester, size: const Size(844, 390));
    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await settle(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')));
    await tester.pump();
    expect(find.text('Exposure'), findsOneWidget);
    expect(find.text('Exposure'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> openDialog(WidgetTester tester, Widget dialog) async {
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('export, batch and new-project sheets fit a ${size.width.round()}x${size.height.round()} phone', (tester) async {
      phone(tester, size: size);
      final photo = buildPcCatalog().first;
      await openDialog(
        tester,
        PcExportDialog(photo: photo, adj: ToneAdjustments.identity, dims: (w: 1500, h: 1000)),
      );
      expect(find.byType(PcExportDialog), findsOneWidget);
      expect(find.text('Export'), findsWidgets);
      expect(tester.takeException(), isNull);

      await openDialog(
        tester,
        PcBatchExportDialog(items: [PcBatchItem(photo: photo, adj: ToneAdjustments.identity, dims: (w: 1500, h: 1000))]),
      );
      expect(find.byType(PcBatchExportDialog), findsOneWidget);
      // On phones the destination is the gallery's Zora album, no folder picker.
      expect(find.byKey(const ValueKey<String>('pc-batch-choose-folder')), findsNothing);
      expect(tester.takeException(), isNull);

      await openDialog(tester, const PcNewProjectDialog());
      expect(find.byType(PcNewProjectDialog), findsOneWidget);
      expect(find.text('Create project'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets('small phones (${size.width.round()}x${size.height.round()}) keep header, tabs and panels usable', (tester) async {
      phone(tester, size: size);
      await tester.pumpWidget(MaterialApp(
        theme: buildPcTheme(),
        home: PcStartScreen(
          onNewProject: () {},
          onOpenPhoto: (_) {},
          onResumeDraft: (_) {},
          onAbout: () {},
        ),
      ));
      await tester.pump();
      expect(find.byKey(const Key('pc-mobile-home-scroll')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
      await settle(tester);
      expect(tester.takeException(), isNull);
      for (final id in const ['photos', 'presets', 'adjust']) {
        await tester.tap(find.byKey(ValueKey<String>('pc-mobile-tab-$id')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      // The export button stays reachable.
      expect(find.text('Export'), findsOneWidget);
    });
  }

  testWidgets('desktop-sized windows keep the fixed three-pane workspace on touch devices', (tester) async {
    phone(tester, size: const Size(1280, 800));
    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcWorkspace()));
    await settle(tester);
    expect(find.byKey(const ValueKey<String>('pc-mobile-tab-adjust')), findsNothing);
    expect(find.text('LIGHT'), findsOneWidget);
    expect(find.text('CATALOG'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
