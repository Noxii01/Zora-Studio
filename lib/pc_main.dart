import 'package:flutter/material.dart';

import 'core/services/photo_library.dart';
import 'core/services/sample_photos.dart';
import 'core/storage/local_storage.dart';
import 'features/pc/pc_desktop_bridge.dart';
import 'features/pc/pc_settings.dart';
import 'features/pc/pc_shell.dart';
import 'features/pc/pc_theme.dart';

/// Dedicated entry point for Zora Studio (Windows .exe via Electron).
/// It shares the tone engine, presets and photo library with the mobile app
/// but presents a purpose-built Lightroom-style desktop workspace.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalStore.init();
  await SamplePhotos.preload();
  try {
    await PhotoLibrary.instance.ensureLoaded();
  } catch (_) {}
  await PcSettings.instance.load();
  PcDesktopBridge.instance.init();
  runApp(const FotografiaDesktopApp());
}

class FotografiaDesktopApp extends StatelessWidget {
  const FotografiaDesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zora Studio',
      debugShowCheckedModeBanner: false,
      theme: buildPcTheme(),
      home: const PcShell(),
    );
  }
}
