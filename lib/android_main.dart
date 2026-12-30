import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/services/photo_library.dart';
import 'core/services/sample_photos.dart';
import 'core/storage/local_storage.dart';
import 'features/pc/pc_desktop_bridge.dart';
import 'features/pc/pc_settings.dart';
import 'features/pc/pc_shell.dart';
import 'features/pc/pc_theme.dart';

/// Entry point for Zora Studio on Android (and any narrow/touch build).
///
/// It runs the exact same PC workspace as the desktop app — tone engine,
/// presets, projects, My Photos — with the shell, start screen and develop
/// workspace laid out for phones and tablets (bottom panel / side panel).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: PcColors.bar,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
  await LocalStore.init();
  await SamplePhotos.preload();
  try {
    await PhotoLibrary.instance.ensureLoaded();
  } catch (_) {}
  await PcSettings.instance.load();
  PcDesktopBridge.instance.init();
  runApp(const ZoraStudioAndroidApp());
}

class ZoraStudioAndroidApp extends StatelessWidget {
  const ZoraStudioAndroidApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zora Studio',
      debugShowCheckedModeBanner: false,
      theme: buildPcTheme(),
      // The develop workspace is a dense desktop-style UI with fixed-height
      // rows; cap very large system font scaling so panels never overflow.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const PcShell(),
    );
  }
}
