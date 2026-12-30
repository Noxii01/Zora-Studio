import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/photo_library.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/features/pc/pc_android_update_models.dart';
import 'package:fotografia/features/pc/pc_android_updates.dart';
import 'package:fotografia/features/pc/pc_desktop_bridge.dart';
import 'package:fotografia/features/pc/pc_layout.dart';
import 'package:fotografia/features/pc/pc_projects.dart';
import 'package:fotografia/features/pc/pc_settings.dart';
import 'package:fotografia/features/pc/pc_shell.dart';
import 'package:fotografia/features/pc/pc_theme.dart';
import 'package:fotografia/features/pc/pc_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _release116 = PcAndroidRelease(
  version: '1.1.6',
  notes: '- Fresh look\n- Android update checks',
  downloadUrl: 'https://github.com/Noxii01/Zora-Studio/releases/download/1.1.6/Zora-Studio-Android-1.1.6.apk',
  pageUrl: 'https://github.com/Noxii01/Zora-Studio/releases/tag/1.1.6',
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
    PcLayout.debugOverrideMobile = null;
    PcAndroidUpdates.instance.debugReset();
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
    PcAndroidUpdates.instance.debugReset();
    PcUpdates.instance.debugReset();
    PcDesktopBridge.instance.debugReset();
  });

  void phone(WidgetTester tester, {Size size = const Size(390, 844)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('pcIsNewerVersion compares semantic versions', () {
    expect(pcIsNewerVersion('1.1.6', '1.1.5'), isTrue);
    expect(pcIsNewerVersion('v1.1.6', '1.1.5'), isTrue);
    expect(pcIsNewerVersion('1.2.0', '1.1.9'), isTrue);
    expect(pcIsNewerVersion('2.0', '1.9.9'), isTrue);
    expect(pcIsNewerVersion('1.1.5', '1.1.5'), isFalse);
    expect(pcIsNewerVersion('1.1.5+8', '1.1.5'), isFalse);
    expect(pcIsNewerVersion('1.1.5', '1.1.6'), isFalse);
    expect(pcIsNewerVersion('1.1.10', '1.1.9'), isTrue);
  });

  testWidgets('Settings → Check for updates shows a newer release and opens the APK URL', (tester) async {
    final u = PcAndroidUpdates.instance;
    u.debugOverrideSupported = true;
    u.debugCurrentVersion = '1.1.5';
    final completer = Completer<PcAndroidRelease>();
    u.debugFetch = () => completer.future;
    final opened = <String>[];
    u.debugOpenUrl = (url) async {
      opened.add(url);
      return true;
    };

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showPcUpdatesDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    expect(find.text('Checking for updates…'), findsOneWidget);
    expect(find.text('Installed version: v1.1.5'), findsOneWidget);

    completer.complete(_release116);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('pc-android-updates-dialog')), findsOneWidget);
    expect(find.text('New update available — v1.1.6'), findsOneWidget);
    expect(find.textContaining('Fresh look'), findsOneWidget);
    expect(find.textContaining('confirm installation'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('pc-android-download')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(opened, [_release116.downloadUrl]);
    expect(find.byKey(const ValueKey<String>('pc-android-updates-dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('up-to-date and network error states can be re-checked', (tester) async {
    final u = PcAndroidUpdates.instance;
    u.debugOverrideSupported = true;
    u.debugCurrentVersion = '1.1.6';
    u.debugFetch = () async => _release116;

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showPcUpdatesDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('You are up to date'), findsOneWidget);
    expect(find.text('Zora Studio v1.1.6'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pc-android-download')), findsNothing);

    u.debugFetch = () async => throw const PcAndroidUpdateException('network');
    await tester.tap(find.text('Check again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Update check failed'), findsOneWidget);
    expect(
      find.text('Couldn\'t reach GitHub. Check your internet connection and try again.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('pc-android-updates-dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed browser launch keeps the dialog open with a hint', (tester) async {
    final u = PcAndroidUpdates.instance;
    u.debugOverrideSupported = true;
    u.debugCurrentVersion = '1.1.5';
    u.debugFetch = () async => _release116;
    u.debugOpenUrl = (_) async => false;

    await tester.pumpWidget(MaterialApp(
      theme: buildPcTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showPcUpdatesDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey<String>('pc-android-download')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('pc-android-updates-dialog')), findsOneWidget);
    expect(
      find.text('Couldn\'t open the browser. Open the GitHub release page and download the APK manually.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android shell offers a newer release at startup with Later / Download APK', (tester) async {
    PcLayout.debugOverrideMobile = true;
    phone(tester);
    final u = PcAndroidUpdates.instance;
    u.debugOverrideSupported = true;
    u.debugCurrentVersion = '1.1.5';
    u.debugFetch = () async => _release116;
    final opened = <String>[];
    u.debugOpenUrl = (url) async {
      opened.add(url);
      return true;
    };

    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.byKey(const ValueKey<String>('pc-android-whats-new')), findsOneWidget);
    expect(find.text('What\'s new in Zora Studio'), findsOneWidget);
    expect(find.text('New update available — v1.1.6'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pc-android-whats-new-notes')), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('pc-android-whats-new-download')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, [_release116.downloadUrl]);
    expect(find.byKey(const ValueKey<String>('pc-android-whats-new')), findsNothing);

    // The offer is shown only once per release and session.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey<String>('pc-android-whats-new')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('desktop builds never run the Android update check', (tester) async {
    PcLayout.debugOverrideMobile = null;
    phone(tester, size: const Size(1440, 900));
    final u = PcAndroidUpdates.instance;
    u.debugOverrideSupported = false;
    u.debugFetch = () async => _release116;

    await tester.pumpWidget(MaterialApp(theme: buildPcTheme(), home: const PcShell()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(u.status, 'idle');
    await u.check(manual: true);
    expect(u.status, 'idle');
    expect(find.byKey(const ValueKey<String>('pc-android-whats-new')), findsNothing);
    expect(find.byKey(const ValueKey<String>('pc-android-updates-dialog')), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Android update strings exist in Slovak and Czech', (tester) async {
    await PcSettings.instance.setLanguage('sk');
    expect(pcT('Download APK'), 'Stiahnuť APK');
    expect(
      pcT('Download in your browser, then confirm installation on your device. '
          'Your presets, drafts and photos stay untouched.'),
      'Stiahne sa v prehliadači, inštaláciu potvrdíš na zariadení. '
      'Tvoje predvoľby, rozpracované projekty a fotky zostanú zachované.',
    );
    expect(
      pcT('Couldn\'t open the browser. Open the GitHub release page and download the APK manually.'),
      'Nepodarilo sa otvoriť prehliadač. Otvor stránku vydania na GitHube a stiahni APK ručne.',
    );
    await PcSettings.instance.setLanguage('cs');
    expect(pcT('Download APK'), 'Stáhnout APK');
    expect(
      pcT('Couldn\'t open the browser. Open the GitHub release page and download the APK manually.'),
      'Nepodařilo se otevřít prohlížeč. Otevři stránku vydání na GitHubu a stáhni APK ručně.',
    );
    await PcSettings.instance.setLanguage('en');
  });
}
