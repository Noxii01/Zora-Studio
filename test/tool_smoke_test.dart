import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/sample_photos.dart';
import 'package:fotografia/core/storage/local_storage.dart';
import 'package:fotografia/core/theme/app_theme.dart';
import 'package:fotografia/core/tools_registry.dart';
import 'package:fotografia/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStore.init();
    await SamplePhotos.preload();
  });

  testWidgets('registry contains 16 editing + 18 planning tools', (tester) async {
    expect(allTools.length, 34);
    expect(toolsInCategory(kEditing).length, 16);
    expect(toolsInCategory(kPlanning).length, 18);
    final ids = allTools.map((t) => t.id).toSet();
    expect(ids.length, 34, reason: 'tool ids must be unique');
  });

  testWidgets('every tool builds and lays out on a phone-sized screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final failures = <String>[];
    for (final tool in allTools) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('host_${tool.id}'),
          child: MaterialApp(theme: buildAppTheme(), home: ToolHost(id: tool.id)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 80));
      final ex = tester.takeException();
      if (ex != null) {
        failures.add('TOOL ${tool.id}: $ex');
      }
    }
    // Dispose every tool so timers / tickers are cancelled cleanly.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    final leftover = tester.takeException();
    if (leftover != null) failures.add('DISPOSE: $leftover');
    expect(failures, isEmpty, reason: failures.join('\n---\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('hub navigation shows Editing, Planning and Saved tabs', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: FotografiaApp()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Editing'), findsWidgets);
    expect(find.text('Pro Tone Editor'), findsOneWidget);

    await tester.tap(find.text('Planning'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Exposure & ND'), findsOneWidget);

    await tester.tap(find.text('Saved & Presets'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Saved & Presets'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
