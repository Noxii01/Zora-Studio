import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/services/photo_library.dart';
import 'core/services/sample_photos.dart';
import 'core/storage/local_storage.dart';
import 'core/theme/app_theme.dart';
import 'core/tools_registry.dart';
import 'features/editing/editing_hub_screen.dart';
import 'features/planning/planning_hub_screen.dart';
import 'features/saved/saved_screen.dart';
import 'shared/widgets/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true;
  await LocalStore.init();
  await SamplePhotos.preload();
  // Restore the on-device photo library (IndexedDB on Web, files on native).
  try {
    await PhotoLibrary.instance.ensureLoaded();
  } catch (_) {}
  runApp(const ProviderScope(child: FotografiaApp()));
}

final GoRouter _router = GoRouter(
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (context, state, child) => HomeShell(child: child),
      routes: [
        GoRoute(path: '/', builder: (context, state) => const EditingHubScreen()),
        GoRoute(path: '/planning', builder: (context, state) => const PlanningHubScreen()),
        GoRoute(path: '/saved', builder: (context, state) => const SavedScreen()),
      ],
    ),
    GoRoute(
      path: '/tool/:id',
      builder: (context, state) => ToolHost(id: state.pathParameters['id'] ?? ''),
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(title: const Text('Not found')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text('That page does not exist: ${state.uri}',
            textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
      ),
    ),
  ),
);

class FotografiaApp extends StatelessWidget {
  const FotografiaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Zora',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: _router,
    );
  }
}

/// Bottom navigation with the three main tabs.
class HomeShell extends StatelessWidget {
  final Widget child;
  const HomeShell({super.key, required this.child});

  static const _routes = ['/', '/planning', '/saved'];

  int _indexFor(BuildContext context) {
    final loc = GoRouterState.of(context).uri.path;
    final i = _routes.indexWhere((r) => r == loc);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final idx = _indexFor(context);
    return Scaffold(
      body: child,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: idx,
          onDestinationSelected: (i) => context.go(_routes[i]),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'Editing',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'Planning',
            ),
            NavigationDestination(
              icon: Icon(Icons.bookmarks_outlined),
              selectedIcon: Icon(Icons.bookmarks_rounded),
              label: 'Saved & Presets',
            ),
          ],
        ),
      ),
    );
  }
}

/// Resolves `/tool/:id` from the registry and renders the tool.
class ToolHost extends StatelessWidget {
  final String id;
  const ToolHost({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    final tool = toolById(id);
    if (tool == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tool unavailable')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.construction_rounded, size: 40, color: AppColors.muted),
                const SizedBox(height: 12),
                Text('This tool ("$id") is not available yet.',
                    textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
                const SizedBox(height: 14),
                PrimaryButton(label: 'Back', icon: Icons.arrow_back_rounded, small: true, onPressed: () => context.pop()),
              ],
            ),
          ),
        ),
      );
    }
    return tool.builder(context);
  }
}
