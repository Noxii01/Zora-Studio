import 'package:flutter/material.dart';

import 'pc_menu.dart';
import 'pc_models.dart';
import 'pc_projects.dart';
import 'pc_settings.dart';
import 'pc_start_screen.dart';
import 'pc_updates.dart';
import 'pc_workspace.dart';

/// Two-screen root for Zora Studio:
/// 1. [PcStartScreen] — a calm Krita-style welcome page with the bundled
///    samples, everything in My Photos, unfinished/saved projects and a New
///    Project flow.
/// 2. [PcWorkspace] — the Lightroom-style develop workspace.
///
/// The chosen language and start-screen preference live in [PcSettings], so
/// toggling the language in either File/Settings menu rebuilds both screens.
/// Automatic-update state is polled from [PcUpdates] and surfaced through the
/// top-right [PcUpdateBanner].
class PcShell extends StatefulWidget {
  const PcShell({super.key});

  @override
  State<PcShell> createState() => _PcShellState();
}

class _PcShellState extends State<PcShell> {
  late bool _workspace;
  String? _projectName;
  PcPhoto? _initialPhoto;
  PcProjectDraft? _initialDraft;
  bool? _showSamples;
  bool? _showBuiltInPresets;
  int _workspaceKey = 0;

  @override
  void initState() {
    super.initState();
    _workspace = !PcSettings.instance.showStartOnLaunch;
    PcUpdates.instance.addListener(_onUpdatesChanged);
    PcUpdates.instance.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerWhatsNew());
  }

  @override
  void dispose() {
    PcUpdates.instance.removeListener(_onUpdatesChanged);
    PcUpdates.instance.stop();
    super.dispose();
  }

  bool _whatsNewShowing = false;

  void _onUpdatesChanged() {
    if (!mounted) return;
    _offerWhatsNew();
  }

  /// Shows the one-time startup "What's new" offer as soon as the automatic
  /// update check locates a newer release (Install now / Later).
  void _offerWhatsNew() {
    if (!mounted || _whatsNewShowing) return;
    final u = PcUpdates.instance;
    if (!u.whatsNewPending) return;
    final version = u.consumeWhatsNew();
    if (version == null) return;
    final notes = u.state.notes;
    _whatsNewShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _whatsNewShowing = false;
        return;
      }
      await showPcWhatsNewDialog(context, version: version, notes: notes);
      _whatsNewShowing = false;
    });
  }

  Future<void> _newProject() async {
    final res = await showDialog<PcNewProjectResult>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => const PcNewProjectDialog(),
    );
    if (!mounted || res == null || res.photos.isEmpty) return;
    final first = res.photos.first;
    final photo = PcPhoto(
      id: 'project-${first.name}-${first.bytes.length}',
      name: first.name,
      bytes: first.bytes,
      kind: 'import',
      raw: first.raw,
    );
    setState(() {
      _projectName = res.name;
      _initialPhoto = photo;
      _initialDraft = null;
      _showSamples = res.showSamples;
      _showBuiltInPresets = res.showBuiltInPresets;
      _workspaceKey++;
      _workspace = true;
    });
  }

  void _openPhoto(PcPhoto p) {
    setState(() {
      _projectName = null;
      _initialPhoto = p;
      _initialDraft = null;
      _showSamples = null;
      _showBuiltInPresets = null;
      _workspaceKey++;
      _workspace = true;
    });
  }

  void _resumeDraft(PcProjectDraft draft) {
    setState(() {
      _projectName = null;
      _initialPhoto = null;
      _initialDraft = draft;
      // The workspace reads these flags from the draft itself.
      _showSamples = null;
      _showBuiltInPresets = null;
      _workspaceKey++;
      _workspace = true;
    });
  }

  void _backToStart() {
    setState(() {
      _workspace = false;
      _initialPhoto = null;
      _initialDraft = null;
      _projectName = null;
      _showSamples = null;
      _showBuiltInPresets = null;
    });
  }

  Future<void> _about() => showPcAboutDialog(context);

  Future<void> _checkUpdates() => showPcUpdatesDialog(context);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PcSettings.instance,
      builder: (context, _) {
        final Widget screen;
        if (_workspace) {
          screen = PcWorkspace(
            key: ValueKey<int>(_workspaceKey),
            projectName: _projectName,
            initialPhoto: _initialPhoto,
            initialDraft: _initialDraft,
            showSamples: _showSamples,
            showBuiltInPresets: _showBuiltInPresets,
            onBackToStart: _backToStart,
            onNewProject: _newProject,
            onAbout: _about,
            onCheckUpdates: _checkUpdates,
          );
        } else {
          screen = PcStartScreen(
            key: const ValueKey<String>('start-screen'),
            onNewProject: _newProject,
            onOpenPhoto: _openPhoto,
            onResumeDraft: _resumeDraft,
            onAbout: _about,
            onCheckUpdates: _checkUpdates,
          );
        }
        return Stack(
          children: [
            Positioned.fill(child: screen),
            const PcUpdateBanner(),
          ],
        );
      },
    );
  }
}
