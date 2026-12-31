import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/photo_data.dart';
import '../../core/services/photo_library.dart';
import '../../core/services/photo_picker.dart';
import '../../shared/widgets/camera_screen.dart';
import 'pc_layout.dart';
import 'pc_menu.dart';
import 'pc_models.dart';
import 'pc_projects.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_updates.dart';
import 'pc_widgets.dart';

/// Result of the Krita-style "New project" dialog.
class PcNewProjectResult {
  final String name;
  final List<PhotoData> photos;

  /// Whether bundled samples and built-in preset groups are shown inside the
  /// new project. My Photos and My Presets are always available.
  final bool showSamples;
  final bool showBuiltInPresets;

  /// The "Live Photo" switch: when true (the default) a live photo picked for
  /// this project gets the motion timeline editor; ordinary stills simply do
  /// not show the timeline. When false the timeline stays hidden for every
  /// photo in the project.
  final bool livePhoto;
  const PcNewProjectResult({
    required this.name,
    required this.photos,
    this.showSamples = true,
    this.showBuiltInPresets = true,
    this.livePhoto = true,
  });
}

/// First of the two screens: a calm Krita-style start page. It lists the
/// bundled sample photos and everything in My Photos, offers "New Project"
/// (pick photos from this PC) and carries the shared File / Settings menus.
class PcStartScreen extends StatefulWidget {
  final VoidCallback onNewProject;
  final void Function(PcPhoto photo) onOpenPhoto;
  final void Function(PcProjectDraft draft) onResumeDraft;
  final VoidCallback onAbout;
  final VoidCallback? onCheckUpdates;

  const PcStartScreen({
    super.key,
    required this.onNewProject,
    required this.onOpenPhoto,
    required this.onResumeDraft,
    required this.onAbout,
    this.onCheckUpdates,
  });

  @override
  State<PcStartScreen> createState() => _PcStartScreenState();
}

class _PcStartScreenState extends State<PcStartScreen> {
  static const double _draftCardWidth = 286;
  static const double _draftGap = 12;

  List<PcProjectDraft> _drafts = const [];
  final ScrollController _draftsScroll = ScrollController();
  String? _toast;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _drafts = PcProjectStore.load();
    PhotoLibrary.instance.addListener(_onLibrary);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _draftsScroll.dispose();
    PhotoLibrary.instance.removeListener(_onLibrary);
    super.dispose();
  }

  /// Vertical mouse wheel over the horizontal draft strip scrolls the strip.
  /// Horizontal trackpad / Shift+wheel gestures are left to Flutter's native
  /// horizontal scrolling.
  void _onDraftsPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0 || event.scrollDelta.dx != 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!_draftsScroll.hasClients) return;
      final pos = _draftsScroll.position;
      final target = (pos.pixels + dy).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
      if ((target - pos.pixels).abs() > 0.01) _draftsScroll.jumpTo(target);
    });
  }

  void _scrollDrafts(double direction) {
    if (!_draftsScroll.hasClients) return;
    final pos = _draftsScroll.position;
    final target = (pos.pixels + direction * (_draftCardWidth + _draftGap))
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    _draftsScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toast = msg);
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  Future<void> _deleteDraft(PcProjectDraft d) async {
    final ok = await pcShowConfirmDialog(
      context,
      title: pcT('Delete unfinished project?'),
      message: '${pcT('Project')} „${d.name}“ ${pcT('and its edits will be removed from this PC. The original photos stay in My Photos.')}',
      confirmLabel: pcT('Delete'),
      icon: Icons.delete_outline_rounded,
      danger: true,
    );
    if (!ok || !mounted) return;
    await PcProjectStore.remove(d.id);
    if (!mounted) return;
    setState(() => _drafts = PcProjectStore.load());
    _showToast('${pcT('Project deleted')} · ${d.name}');
  }

  Future<void> _showPhotoMenu(PcPhoto p, Offset position) {
    return showPcContextMenu(
      context,
      globalPosition: position,
      entries: [
        PcMenuEntry(
          label: 'Open',
          icon: Icons.open_in_new_rounded,
          onTap: () => widget.onOpenPhoto(p),
        ),
        PcMenuEntry.sep,
        PcMenuEntry(
          label: p.isSample ? 'Hide sample…' : 'Delete photo…',
          icon: p.isSample ? Icons.hide_image_outlined : Icons.delete_outline_rounded,
          onTap: () => unawaited(_deletePhoto(p)),
        ),
      ],
    );
  }

  Future<void> _deletePhoto(PcPhoto p) async {
    if (p.isSample) {
      final ok = await pcShowConfirmDialog(
        context,
        title: pcT('Hide sample photo?'),
        message: pcT(
          'This bundled sample will be hidden from the start screen and catalog. You can restore hidden samples in Settings.',
        ),
        confirmLabel: pcT('Delete'),
        icon: Icons.hide_image_outlined,
        danger: true,
      );
      if (!ok || !mounted) return;
      await PcSettings.instance.hideSample(p.id);
      if (!mounted) return;
      _showToast('${pcT('Sample hidden')} · ${p.name}');
      return;
    }
    final libId = p.libraryId;
    if (libId == null) return;
    final ok = await pcShowConfirmDialog(
      context,
      title: pcT('Delete photo?'),
      message: pcT('This photo will be removed from My Photos on this PC. Original files are not affected.'),
      confirmLabel: pcT('Delete'),
      icon: Icons.delete_outline_rounded,
      danger: true,
    );
    if (!ok || !mounted) return;
    await PhotoLibrary.instance.remove(libId);
    if (!mounted) return;
    _showToast('${pcT('Photo deleted')} · ${p.name}');
  }

  String _kindLabel(PcPhoto p) {
    if (p.isLive) return 'Live Photo';
    if (p.isRaw) return 'RAW';
    if (p.kind == 'sample') return 'Sample';
    if (p.kind == 'export' || p.kind == 'edit') return 'Edited';
    return 'Imported';
  }

  Color _kindColor(PcPhoto p) {
    if (p.isLive) return PcColors.red;
    if (p.isRaw) return PcColors.accentHi;
    if (p.kind == 'sample') return PcColors.muted;
    if (p.kind == 'export' || p.kind == 'edit') return PcColors.accent;
    return PcColors.blue;
  }

  @override
  Widget build(BuildContext context) {
    final catalog = buildPcCatalog();
    final samples = catalog.where((p) => p.isSample).toList();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): widget.onNewProject,
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): widget.onNewProject,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: PcColors.bg,
          body: Stack(
            children: [
              const Positioned.fill(child: CustomPaint(painter: _PcWelcomeBackdrop())),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, screen) {
                    if (PcLayout.useMobileStart(screen.maxWidth, screen.maxHeight)) {
                      return Column(
                        children: [
                          _mobileTopBar(context, samples),
                          Expanded(child: _mobileHome(context, catalog, screen.maxWidth)),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        _topBar(context, samples),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, c) {
                              final wide = c.maxWidth >= 1120;
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(width: wide ? 300 : 270, child: _introPanel(context)),
                                  Container(width: 1, color: PcColors.border),
                                  Expanded(child: _recentPanel(catalog)),
                                  if (wide) ...[
                                    Container(width: 1, color: PcColors.border),
                                    SizedBox(width: 280, child: _tipsPanel(context)),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (_toast != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 28 + MediaQuery.paddingOf(context).bottom,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                        decoration: BoxDecoration(
                          color: PcColors.panelAlt,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: PcColors.accent.withValues(alpha: 0.45)),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6)),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle_outline_rounded, size: 14, color: PcColors.accent),
                            const SizedBox(width: 7),
                            Text(
                              _toast!,
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: PcColors.text),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _brand() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: PcColors.accent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Icon(Icons.photo_camera_rounded, size: 15, color: PcColors.accentInk),
        ),
        const SizedBox(width: 9),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ZORA',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 2.4, height: 1.1),
            ),
            const SizedBox(height: 2),
            Text(pcT('STUDIO · DEVELOP'), style: pcOverline.copyWith(fontSize: 7.8, letterSpacing: 1.6)),
          ],
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context, List<PcPhoto> samples) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(bottom: BorderSide(color: PcColors.border)),
      ),
      child: Row(
        children: [
          _brand(),
          const SizedBox(width: 18),
          const SizedBox(
            width: 1,
            height: 20,
            child: ColoredBox(color: PcColors.border),
          ),
          const SizedBox(width: 10),
          PcMenuButton(
            label: 'File',
            entries: [
              PcMenuEntry(
                label: 'New Project…',
                icon: Icons.note_add_outlined,
                shortcut: 'Ctrl+N',
                onTap: widget.onNewProject,
              ),
              PcMenuEntry(
                label: 'Open Photos…',
                icon: Icons.add_photo_alternate_outlined,
                shortcut: 'Ctrl+O',
                onTap: widget.onNewProject,
              ),
              PcMenuEntry.sep,
              PcMenuEntry(
                label: 'Open Sample Project',
                icon: Icons.photo_library_outlined,
                onTap: samples.isEmpty ? null : () => widget.onOpenPhoto(samples.first),
              ),
            ],
          ),
          const SizedBox(width: 2),
          PcMenuButton(
            label: 'Settings',
            entries: pcSettingsMenuEntries(
              onAbout: widget.onAbout,
              onCheckUpdates: widget.onCheckUpdates ?? () => unawaited(showPcUpdatesDialog(context)),
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: PcColors.panel,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: PcColors.borderSoft),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.offline_bolt_outlined, size: 12, color: PcColors.green),
                const SizedBox(width: 5),
                Text(
                  pcT('Free forever · offline'),
                  style: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600, color: PcColors.textDim),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ touch layout
  // Android phone layout: the same welcome screen stacked into one vertical
  // scroll — compact header, intro card with the two start buttons, unfinished
  // projects, a two-column photo grid and the quick-start / language panel.

  Widget _mobileTopBar(BuildContext context, List<PcPhoto> samples) {
    final entries = [
      PcMenuEntry(
        label: 'New Project…',
        icon: Icons.note_add_outlined,
        onTap: widget.onNewProject,
      ),
      PcMenuEntry(
        label: 'Open Photos…',
        icon: Icons.add_photo_alternate_outlined,
        onTap: widget.onNewProject,
      ),
      PcMenuEntry.sep,
      PcMenuEntry(
        label: 'Open Sample Project',
        icon: Icons.photo_library_outlined,
        onTap: samples.isEmpty ? null : () => widget.onOpenPhoto(samples.first),
      ),
    ];
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(bottom: BorderSide(color: PcColors.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 4),
          _brand(),
          const Spacer(),
          PcMenuButton(
            label: 'File',
            icon: Icons.menu_rounded,
            tooltip: pcT('File'),
            entries: entries,
          ),
          PcMenuButton(
            label: 'Settings',
            icon: Icons.settings_outlined,
            tooltip: pcT('Settings'),
            entries: pcSettingsMenuEntries(
              onAbout: widget.onAbout,
              onCheckUpdates: widget.onCheckUpdates ?? () => unawaited(showPcUpdatesDialog(context)),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _mobileHome(BuildContext context, List<PcPhoto> catalog, double width) {
    return SingleChildScrollView(
      key: const Key('pc-mobile-home-scroll'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _mobileIntro(context),
          _mobileRecent(catalog, width),
          _tipsPanel(context, fill: false),
        ],
      ),
    );
  }

  Widget _mobileIntro(BuildContext context) {
    return Container(
      color: PcColors.section,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: PcColors.inset,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: PcColors.accent, width: 2),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 8)),
                  ],
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Z',
                  style: TextStyle(fontSize: 31, fontWeight: FontWeight.w900, color: PcColors.accent, height: 1),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pcT('Welcome to Zora Studio'),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.18, letterSpacing: -0.2),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      pcT(
                        'A calm, offline darkroom for your photographs. No account, no cloud, no subscription - everything is rendered on this PC.',
                      ),
                      style: const TextStyle(fontSize: 11.5, height: 1.5, color: PcColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _StartButton(
            label: pcT('New Project'),
            icon: Icons.add_rounded,
            primary: true,
            onTap: widget.onNewProject,
          ),
          const SizedBox(height: 10),
          _StartButton(
            label: pcT('Open Photos'),
            icon: Icons.folder_open_rounded,
            onTap: widget.onNewProject,
          ),
          const SizedBox(height: 10),
          Text(
            pcT('Start a new project and load photos'),
            style: const TextStyle(fontSize: 10.5, height: 1.45, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  Widget _mobileRecent(List<PcPhoto> catalog, double width) {
    final cols = width >= 600 ? 3 : 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_drafts.isNotEmpty) ...[
            Row(
              children: [
                Text(
                  pcT('Unfinished projects'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.1),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: PcColors.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: PcColors.accent.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    '${_drafts.length}',
                    style: const TextStyle(fontSize: 9.6, fontWeight: FontWeight.w800, color: PcColors.accentHi),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              pcT('Continue where you left off, or delete a project you no longer need'),
              style: const TextStyle(fontSize: 11, color: PcColors.muted),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 152,
              child: ListView.separated(
                key: const Key('pc-drafts-list'),
                controller: _draftsScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 4, right: 4),
                itemCount: _drafts.length,
                separatorBuilder: (_, _) => const SizedBox(width: _draftGap),
                itemBuilder: (context, i) => _draftCard(_drafts[i], catalog),
              ),
            ),
            const SizedBox(height: 18),
          ],
          Text(
            pcT('Recent photos'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.1),
          ),
          const SizedBox(height: 3),
          Text(
            pcT('Samples & My Photos'),
            style: const TextStyle(fontSize: 11, color: PcColors.muted),
          ),
          const SizedBox(height: 14),
          if (catalog.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  const Icon(Icons.photo_library_outlined, size: 34, color: PcColors.faint),
                  const SizedBox(height: 10),
                  Text(
                    pcT('No photos yet'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: PcColors.textDim),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    pcT('Create a new project to load photos from this PC.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, color: PcColors.muted),
                  ),
                  const SizedBox(height: 16),
                  _StartButton(
                    label: pcT('New Project'),
                    icon: Icons.add_rounded,
                    primary: true,
                    width: 190,
                    onTap: widget.onNewProject,
                  ),
                ],
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.9,
              ),
              itemCount: catalog.length,
              itemBuilder: (context, i) => _photoCard(catalog[i]),
            ),
        ],
      ),
    );
  }

  Widget _introPanel(BuildContext context) {
    return Container(
      color: PcColors.section,
      padding: const EdgeInsets.fromLTRB(24, 34, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: PcColors.inset,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: PcColors.accent, width: 2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 8)),
              ],
            ),
            alignment: Alignment.center,
            child: const Text(
              'Z',
              style: TextStyle(fontSize: 38, fontWeight: FontWeight.w900, color: PcColors.accent, height: 1),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            pcT('Welcome to Zora Studio'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2),
          ),
          const SizedBox(height: 10),
          Text(
            pcT(
              'A calm, offline darkroom for your photographs. No account, no cloud, no subscription — everything is rendered on this PC.',
            ),
            style: const TextStyle(fontSize: 12, height: 1.55, color: PcColors.muted),
          ),
          const SizedBox(height: 28),
          _StartButton(
            label: pcT('New Project'),
            icon: Icons.add_rounded,
            primary: true,
            onTap: widget.onNewProject,
          ),
          const SizedBox(height: 10),
          _StartButton(
            label: pcT('Open Photos'),
            icon: Icons.folder_open_rounded,
            onTap: widget.onNewProject,
          ),
          const SizedBox(height: 12),
          Text(
            pcT('Start a new project and load photos'),
            style: const TextStyle(fontSize: 10.5, height: 1.45, color: PcColors.faint),
          ),
          const Spacer(),
          Row(
            children: [
              const Icon(Icons.offline_bolt_outlined, size: 15, color: PcColors.green),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  pcT('Everything runs locally on this PC. No account, no cloud, free forever.'),
                  style: const TextStyle(fontSize: 10.2, height: 1.45, color: PcColors.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _recentPanel(List<PcPhoto> catalog) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_drafts.isNotEmpty) ...[
            LayoutBuilder(
              builder: (context, box) {
                final contentWidth = _drafts.length * _draftCardWidth + (_drafts.length - 1) * _draftGap;
                final overflow = contentWidth > box.maxWidth;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          pcT('Unfinished projects'),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.1),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: PcColors.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: PcColors.accent.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            '${_drafts.length}',
                            style: const TextStyle(fontSize: 9.6, fontWeight: FontWeight.w800, color: PcColors.accentHi),
                          ),
                        ),
                        const Spacer(),
                        if (overflow)
                          AnimatedBuilder(
                            animation: _draftsScroll,
                            builder: (context, _) {
                              final has = _draftsScroll.hasClients;
                              final canLeft = has &&
                                  _draftsScroll.position.pixels > _draftsScroll.position.minScrollExtent + 0.5;
                              final canRight = has
                                  ? _draftsScroll.position.pixels < _draftsScroll.position.maxScrollExtent - 0.5
                                  : true;
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _DraftScrollButton(
                                    icon: Icons.chevron_left_rounded,
                                    tooltip: pcT('Scroll drafts left'),
                                    enabled: canLeft,
                                    onTap: () => _scrollDrafts(-1),
                                  ),
                                  const SizedBox(width: 6),
                                  _DraftScrollButton(
                                    icon: Icons.chevron_right_rounded,
                                    tooltip: pcT('Scroll drafts right'),
                                    enabled: canRight,
                                    onTap: () => _scrollDrafts(1),
                                  ),
                                ],
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      pcT('Continue where you left off, or delete a project you no longer need'),
                      style: const TextStyle(fontSize: 11, color: PcColors.muted),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 152,
                      child: Scrollbar(
                        controller: _draftsScroll,
                        thumbVisibility: overflow,
                        trackVisibility: overflow,
                        interactive: true,
                        thickness: 6,
                        radius: const Radius.circular(3),
                        child: Listener(
                          onPointerSignal: _onDraftsPointerSignal,
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(
                              dragDevices: {
                                PointerDeviceKind.touch,
                                PointerDeviceKind.mouse,
                                PointerDeviceKind.trackpad,
                                PointerDeviceKind.stylus,
                                PointerDeviceKind.invertedStylus,
                              },
                            ),
                            child: ListView.separated(
                              key: const Key('pc-drafts-list'),
                              controller: _draftsScroll,
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.only(bottom: 12, right: 4),
                              itemCount: _drafts.length,
                              separatorBuilder: (_, _) => const SizedBox(width: _draftGap),
                              itemBuilder: (context, i) => _draftCard(_drafts[i], catalog),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
          ],
          Text(
            pcT('Recent photos'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.1),
          ),
          const SizedBox(height: 3),
          Text(
            pcT('Samples & My Photos'),
            style: const TextStyle(fontSize: 11, color: PcColors.muted),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: catalog.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.photo_library_outlined, size: 34, color: PcColors.faint),
                        const SizedBox(height: 10),
                        Text(
                          pcT('No photos yet'),
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: PcColors.textDim),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          pcT('Create a new project to load photos from this PC.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11.5, color: PcColors.muted),
                        ),
                        const SizedBox(height: 16),
                        _StartButton(
                          label: pcT('New Project'),
                          icon: Icons.add_rounded,
                          primary: true,
                          width: 190,
                          onTap: widget.onNewProject,
                        ),
                      ],
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.only(right: 4, bottom: 8),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 250,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 1.06,
                    ),
                    itemCount: catalog.length,
                    itemBuilder: (context, i) => _photoCard(catalog[i]),
                  ),
          ),
        ],
      ),
    );
  }

  PcPhoto? _draftThumb(PcProjectDraft d, List<PcPhoto> catalog) {
    final refs = <String>[
      if (d.activeRef != null && d.activeRef!.isNotEmpty) d.activeRef!,
      for (final p in d.photos) p.ref,
    ];
    for (final ref in refs) {
      for (final p in catalog) {
        if (p.id == ref) return p;
      }
    }
    return null;
  }

  String _draftWhen(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final hm = '${two(dt.hour)}:${two(dt.minute)}';
    final sameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    return sameDay ? hm : '${dt.day}. ${dt.month}. $hm';
  }

  Widget _draftCard(PcProjectDraft d, List<PcPhoto> catalog) {
    final thumb = _draftThumb(d, catalog);
    final countLabel = '${d.editedCount} ${pcT(d.editedCount == 1 ? 'edited photo' : 'edited photos')}';
    final when = _draftWhen(d.updated);
    final badgeColor = d.saved ? PcColors.accent : PcColors.blue;
    return SizedBox(
      width: _draftCardWidth,
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onResumeDraft(d),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: PcColors.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: hover ? PcColors.accent : PcColors.border, width: hover ? 1.2 : 1),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: hover ? 0.45 : 0.28), blurRadius: hover ? 18 : 10, offset: const Offset(0, 6)),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 96,
                  color: PcColors.inset,
                  child: thumb == null
                      ? const Icon(Icons.photo_outlined, size: 26, color: PcColors.faint)
                      : Image.memory(
                          thumb.bytes,
                          fit: BoxFit.cover,
                          cacheWidth: 240,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                        ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(11, 9, 6, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            pcT(d.saved ? 'SAVED' : 'DRAFT').toUpperCase(),
                            style: TextStyle(
                              fontSize: 7.6,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: badgeColor,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          d.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: PcColors.text, height: 1.2),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          when.isEmpty ? countLabel : '$countLabel · $when',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.8, color: PcColors.muted),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Container(
                              height: 24,
                              padding: const EdgeInsets.symmetric(horizontal: 9),
                              decoration: BoxDecoration(
                                color: PcColors.accent.withValues(alpha: hover ? 0.95 : 0.16),
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: PcColors.accent.withValues(alpha: 0.7)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 12,
                                    color: hover ? PcColors.accentInk : PcColors.accentHi,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    pcT('Continue'),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: hover ? PcColors.accentInk : PcColors.accentHi,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Tooltip(
                              message: pcT('Delete project'),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => unawaited(_deleteDraft(d)),
                                child: SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Icon(Icons.delete_outline_rounded, size: 16, color: hover ? PcColors.red : PcColors.muted),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _photoCard(PcPhoto p) {
    final color = _kindColor(p);
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onOpenPhoto(p),
        onSecondaryTapUp: (d) => unawaited(_showPhotoMenu(p, d.globalPosition)),
        onLongPressStart: (d) => unawaited(_showPhotoMenu(p, d.globalPosition)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  color: PcColors.inset,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: hover ? PcColors.accent : PcColors.border, width: hover ? 1.3 : 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: hover ? 0.5 : 0.32),
                      blurRadius: hover ? 18 : 10,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(
                      p.bytes,
                      fit: BoxFit.cover,
                      cacheWidth: 420,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                    ),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 4.5,
                              height: 4.5,
                              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              pcT(_kindLabel(p)).toUpperCase(),
                              style: TextStyle(
                                fontSize: 7.8,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: color == PcColors.muted ? PcColors.textDim : color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (hover)
                      const Positioned(
                        right: 8,
                        bottom: 8,
                        child: Icon(Icons.arrow_forward_rounded, size: 17, color: PcColors.accentHi),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.8,
                fontWeight: FontWeight.w600,
                color: hover ? PcColors.text : PcColors.textDim,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tipsPanel(BuildContext context, {bool fill = true}) {
    final s = PcSettings.instance;
    return Container(
      color: PcColors.section,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(pcT('Quick start').toUpperCase(), style: pcOverline.copyWith(fontSize: 8.8)),
          const SizedBox(height: 12),
          _tip('1', pcT('New project → choose photos → develop → export.')),
          const SizedBox(height: 10),
          _tip('2', pcT('Pick any photo below to jump straight into the workspace.')),
          const SizedBox(height: 10),
          _tip('3', pcT('Use File → Save Preset to keep a look for later.')),
          const SizedBox(height: 10),
          _tip('4', pcT('Open camera RAW files too (CR2, CR3, NEF, ARW, DNG, RAF…).')),
          const SizedBox(height: 10),
          _tip('5', pcT('Masking in the right panel brightens a sky or paints local light.')),
          const SizedBox(height: 18),
          const Divider(height: 1, color: PcColors.borderSoft),
          const SizedBox(height: 16),
          Text(pcT('Language').toUpperCase(), style: pcOverline.copyWith(fontSize: 8.8)),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: _LangChip(
                  label: 'English',
                  selected: s.language == 'en',
                  onTap: () => s.setLanguage('en'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _LangChip(
                  label: 'Slovenčina',
                  selected: s.language == 'sk',
                  onTap: () => s.setLanguage('sk'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _LangChip(
                  label: 'Čeština',
                  selected: s.language == 'cs',
                  onTap: () => s.setLanguage('cs'),
                ),
              ),
            ],
          ),
          if (fill) const Spacer() else const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: PcColors.inset,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: PcColors.borderSoft),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ZORA STUDIO', style: pcOverline.copyWith(fontSize: 8.4, color: PcColors.accent)),
                const SizedBox(height: 6),
                Text(
                  pcT('Everything runs locally on this PC. No account, no cloud, free forever.'),
                  style: const TextStyle(fontSize: 10.2, height: 1.45, color: PcColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tip(String n, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: PcColors.accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: PcColors.accent.withValues(alpha: 0.45)),
          ),
          child: Text(
            n,
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: PcColors.accentHi),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 11, height: 1.45, color: PcColors.textDim),
          ),
        ),
      ],
    );
  }
}

class _PcWelcomeBackdrop extends CustomPainter {
  const _PcWelcomeBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = PcColors.bg);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.75, -0.85),
          radius: 1.25,
          colors: [Color(0x22D6A05A), Color(0x00000000)],
        ).createShader(rect),
    );
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.014)
      ..strokeWidth = 1;
    const step = 48.0;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = 0.0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(covariant _PcWelcomeBackdrop oldDelegate) => false;
}

class _DraftScrollButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _DraftScrollButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PcHover(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: enabled && hover ? PcColors.panelAlt : PcColors.panel,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: enabled && hover ? PcColors.accent : PcColors.border),
            ),
            child: Icon(
              icon,
              size: 17,
              color: !enabled ? PcColors.faint : (hover ? PcColors.accentHi : PcColors.textDim),
            ),
          ),
        ),
      ),
    );
  }
}

class _StartButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;
  final double? width;

  const _StartButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: width ?? double.infinity,
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: primary
                ? (hover ? PcColors.accentHi : PcColors.accent)
                : (hover ? const Color(0xFF2A2E34) : PcColors.panel),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: primary ? PcColors.accent : PcColors.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: primary ? PcColors.accentInk : PcColors.accentHi),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w700,
                  color: primary ? PcColors.accentInk : PcColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LangChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? PcColors.accent.withValues(alpha: 0.16)
                : (hover ? Colors.white.withValues(alpha: 0.05) : PcColors.panel),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: selected ? PcColors.accent : PcColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.8,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? PcColors.accentHi : PcColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog opened by "New Project": name the project and pick photos from this
/// PC. The picker files everything into My Photos automatically so the new
/// project opens with the first chosen photo in the develop workspace.
class PcNewProjectDialog extends StatefulWidget {
  final String? initialName;
  const PcNewProjectDialog({super.key, this.initialName});

  @override
  State<PcNewProjectDialog> createState() => _PcNewProjectDialogState();
}

class _PcNewProjectDialogState extends State<PcNewProjectDialog> {
  late final TextEditingController _name;
  final List<PhotoData> _photos = [];
  bool _picking = false;
  bool _showSamples = true;
  bool _showBuiltInPresets = true;
  bool _livePhoto = true;
  String? _warn;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName ?? pcT('Untitled Project'));
    _showSamples = PcSettings.instance.showSamples;
    _showBuiltInPresets = PcSettings.instance.showBuiltInPresets;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picked = await pickOriginalPhotosDetailed(limit: 24);
      if (!mounted) return;
      _addPicked(picked);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  /// Separate Android file-browser action for phone RAW / DNG files that the
  /// normal gallery picker may hide. The gallery stays the default for photos.
  Future<void> _pickRaw() async {
    if (_picking || !canBrowseRawFiles) return;
    setState(() => _picking = true);
    try {
      final picked = await pickRawPhotosDetailed(limit: 24);
      if (!mounted) return;
      _addPicked(picked);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _addPicked(PickedPhotos picked) {
    setState(() {
      if (picked.photos.isNotEmpty) {
        for (final p in picked.photos) {
          final dup = _photos.any((e) => e.name == p.name && e.bytes.length == p.bytes.length);
          if (!dup) _photos.add(p);
        }
      }
      if (picked.failedRaw.isEmpty) {
        _warn = null;
      } else {
        final extra = picked.failedRaw.length > 1 ? ' +${picked.failedRaw.length - 1}' : '';
        _warn = '${pcT('This RAW has no embedded preview')}: ${picked.failedRaw.first}$extra';
      }
    });
  }

  void _setShowSamples(bool value) {
    setState(() => _showSamples = value);
    unawaited(PcSettings.instance.setShowSamples(value));
  }

  void _setShowBuiltInPresets(bool value) {
    setState(() => _showBuiltInPresets = value);
    unawaited(PcSettings.instance.setShowBuiltInPresets(value));
  }

  /// Opens the in-app camera with a live viewfinder (phones only). The user
  /// can shoot a classic still photo or a Live Photo right there; the result is
  /// filed in My Photos and added to the project. The initial mode follows the
  /// Live Photo switch, and the mode can still be changed above the shutter.
  Future<void> _pickWithCamera() async {
    if (_picking || !inAppCameraSupported) return;
    setState(() => _warn = null);
    final p = await showInAppCamera(
      context,
      initialMode: _livePhoto ? CameraMode.live : CameraMode.photo,
      translate: pcT,
    );
    if (!mounted || p == null) return;
    try {
      await PhotoLibrary.instance.addPhoto(p, kind: p.isLive ? 'live' : 'import');
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      final dup = _photos.any((e) =>
          e.name == p.name && e.bytes.length == p.bytes.length && e.motion.length == p.motion.length);
      if (!dup) _photos.add(p);
      // Shooting a Live Photo implies keeping the motion timeline on.
      if (p.isLive) _livePhoto = true;
      _warn = null;
    });
  }

  /// Picks a photo already stored in My Photos (including Live Photos captured
  /// earlier, with their motion frames intact).
  Future<void> _pickFromLibrary() async {
    if (_picking) return;
    final items = PhotoLibrary.instance.items;
    if (items.isEmpty) {
      setState(() => _warn = pcT('No photos in My Photos yet. Import or capture one first.'));
      return;
    }
    final picked = await showDialog<PhotoData>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _PcLibraryPickDialog(items: items),
    );
    if (!mounted || picked == null) return;
    setState(() {
      final dup = _photos.any((e) =>
          e.name == picked.name &&
          e.bytes.length == picked.bytes.length &&
          e.motion.length == picked.motion.length);
      if (!dup) _photos.add(picked);
      _warn = null;
    });
  }

  void _create() {
    if (_photos.isEmpty) return;
    final name = _name.text.trim().isEmpty ? pcT('Untitled Project') : _name.text.trim();
    Navigator.of(context).pop(PcNewProjectResult(
      name: name,
      photos: List<PhotoData>.unmodifiable(_photos),
      showSamples: _showSamples,
      showBuiltInPresets: _showBuiltInPresets,
      livePhoto: _livePhoto,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = _photos.isNotEmpty;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.all(PcLayout.isMobilePlatform ? 14 : 24),
      child: Container(
        width: 540,
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 36, offset: const Offset(0, 14))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: PcColors.bar,
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: PcColors.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Icon(Icons.note_add_outlined, size: 16, color: PcColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      pcT('New project'),
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: pcT('Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 18, color: PcColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    pcT('Project name'),
                    style: pcLabel.copyWith(fontWeight: FontWeight.w600, color: PcColors.textDim),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _name,
                    autofocus: true,
                    style: const TextStyle(fontSize: 12.5, color: PcColors.text, fontWeight: FontWeight.w500),
                    onSubmitted: (_) => _create(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        pcT('Photos').toUpperCase(),
                        style: pcOverline.copyWith(fontSize: 8.8),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${_photos.length}',
                        style: pcOverline.copyWith(fontSize: 8.8, color: PcColors.accent),
                      ),
                      const Spacer(),
                      _DialogAction(
                        label: _picking ? '…' : pcT('Choose photos…'),
                        icon: Icons.add_photo_alternate_outlined,
                        onTap: _picking ? null : () => unawaited(_pick()),
                      ),
                      if (canBrowseRawFiles) ...[
                        const SizedBox(width: 6),
                        _DialogAction(
                          label: pcT('RAW / DNG…'),
                          icon: Icons.raw_on_rounded,
                          onTap: _picking ? null : () => unawaited(_pickRaw()),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    // The empty-state hint wraps onto several lines on narrow
                    // phones, so it may grow; only the picked-photo list is capped.
                    constraints: BoxConstraints(minHeight: 112, maxHeight: _photos.isEmpty ? double.infinity : 156),
                    decoration: BoxDecoration(
                      color: PcColors.inset,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: PcColors.borderSoft),
                    ),
                    child: _photos.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      pcT(
                                        'Choose a few photos to start the project. They are saved to My Photos automatically.',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(fontSize: 11.2, height: 1.45, color: PcColors.muted),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      pcT('JPEG, PNG, WebP and camera RAW (CR2, CR3, NEF, ARW, DNG, RAF…) are supported. Pick photos from your gallery, or use RAW / DNG… to browse RAW files on Android. RAW files open from the preview inside the file.'),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(fontSize: 10.2, height: 1.4, color: PcColors.faint),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            itemCount: _photos.length,
                            itemBuilder: (context, i) {
                              final p = _photos[i];
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(2),
                                        border: Border.all(color: PcColors.border),
                                        color: PcColors.panel,
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Image.memory(p.bytes, fit: BoxFit.cover, cacheWidth: 90),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.2, color: PcColors.textDim),
                                      ),
                                    ),
                                    if (p.isLive)
                                      Container(
                                        margin: const EdgeInsets.only(left: 6),
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: PcColors.red.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(2),
                                          border: Border.all(color: PcColors.red.withValues(alpha: 0.45), width: 0.7),
                                        ),
                                        child: const Text(
                                          'LIVE',
                                          style: TextStyle(
                                            fontSize: 7.6,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.6,
                                            color: PcColors.red,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    if (p.isRaw)
                                      Container(
                                        margin: const EdgeInsets.only(left: 6),
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: PcColors.accent.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(2),
                                          border: Border.all(color: PcColors.accent.withValues(alpha: 0.45), width: 0.7),
                                        ),
                                        child: const Text(
                                          'RAW',
                                          style: TextStyle(
                                            fontSize: 7.6,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.6,
                                            color: PcColors.accentHi,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: pcT('Cancel'),
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.close_rounded, size: 14, color: PcColors.faint),
                                      onPressed: () => setState(() => _photos.removeAt(i)),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  if (inAppCameraSupported) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _DialogAction(
                          label: pcT('Camera'),
                          icon: Icons.photo_camera_rounded,
                          onTap: _picking ? null : () => unawaited(_pickWithCamera()),
                        ),
                        _DialogAction(
                          label: pcT('My Photos'),
                          icon: Icons.photo_library_outlined,
                          onTap: _picking ? null : () => unawaited(_pickFromLibrary()),
                        ),
                      ],
                    ),
                  ],
                  if (_warn != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(Icons.info_outline_rounded, size: 13, color: PcColors.accent),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _warn!,
                                  style: const TextStyle(fontSize: 10.6, height: 1.4, color: PcColors.accentHi),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  pcT('RAW files are opened from the preview stored inside the file — no template or preset is needed. If a RAW has no preview, choose another photo.'),
                                  style: const TextStyle(fontSize: 10, height: 1.35, color: PcColors.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    pcT('In this project').toUpperCase(),
                    style: pcOverline.copyWith(fontSize: 8.8),
                  ),
                  const SizedBox(height: 7),
                  _PcProjectOption(
                    title: 'Show sample photos',
                    subtitle: 'Bundled examples appear in the catalog.',
                    value: _showSamples,
                    onChanged: _setShowSamples,
                  ),
                  const SizedBox(height: 6),
                  _PcProjectOption(
                    title: 'Show built-in presets',
                    subtitle: 'Ready-made looks appear together with My Presets.',
                    value: _showBuiltInPresets,
                    onChanged: _setShowBuiltInPresets,
                  ),
                  const SizedBox(height: 6),
                  _PcProjectOption(
                    title: 'Live Photo',
                    subtitle: 'Show the motion timeline for live photos in the editor.',
                    value: _livePhoto,
                    onChanged: (v) => setState(() => _livePhoto = v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(Icons.lock_outline_rounded, size: 12, color: PcColors.muted),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          pcT('My Photos and My Presets are always shown.'),
                          style: const TextStyle(fontSize: 10.2, height: 1.4, color: PcColors.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogAction(label: pcT('Cancel'), onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  _DialogAction(
                    label: pcT('Create project'),
                    primary: true,
                    icon: Icons.arrow_forward_rounded,
                    onTap: canCreate ? _create : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PcProjectOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PcProjectOption({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: value
                ? PcColors.accent.withValues(alpha: 0.09)
                : (hover ? Colors.white.withValues(alpha: 0.04) : PcColors.inset),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: value ? PcColors.accent.withValues(alpha: 0.55) : PcColors.borderSoft,
            ),
          ),
          child: Row(
            children: [
              Icon(
                value ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                size: 17,
                color: value ? PcColors.accent : PcColors.muted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pcT(title),
                      style: TextStyle(
                        fontSize: 11.6,
                        fontWeight: FontWeight.w700,
                        color: value ? PcColors.text : PcColors.textDim,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      pcT(subtitle),
                      style: const TextStyle(fontSize: 10.2, height: 1.35, color: PcColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogAction extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;

  const _DialogAction({required this.label, this.icon, this.onTap, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : 0.42,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: primary
                  ? (hover ? PcColors.accentHi : PcColors.accent)
                  : (hover ? Colors.white.withValues(alpha: 0.06) : PcColors.panelAlt),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: primary ? PcColors.accent : PcColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: primary ? PcColors.accentInk : PcColors.textDim),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.4,
                    fontWeight: FontWeight.w700,
                    color: primary ? PcColors.accentInk : PcColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Picker over My Photos for the New Project dialog. Live Photos keep their
/// motion frames so the project can edit their timeline.
class _PcLibraryPickDialog extends StatelessWidget {
  final List<LibraryPhoto> items;
  const _PcLibraryPickDialog({required this.items});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(18),
      child: Container(
        width: 430,
        constraints: const BoxConstraints(maxHeight: 480),
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 12)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: PcColors.bar,
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  const Icon(Icons.photo_library_outlined, size: 16, color: PcColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pcT('Choose from My Photos'),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: pcT('Close'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 18, color: PcColors.muted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Flexible(
              child: ListView.builder(
                padding: const EdgeInsets.all(10),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final it = items[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PcHover(
                      cursor: SystemMouseCursors.click,
                      builder: (context, hover) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).pop(PhotoData(
                          bytes: it.bytes,
                          name: it.name,
                          motion: it.motion,
                          raw: it.raw,
                        )),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: hover ? Colors.white.withValues(alpha: 0.05) : PcColors.inset,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: PcColors.borderSoft),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 46,
                                height: 34,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(color: PcColors.border),
                                  color: PcColors.panel,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Image.memory(it.bytes, fit: BoxFit.cover, cacheWidth: 120),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      it.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.6, color: PcColors.text),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      it.isLive
                                          ? 'Live Photo · ${it.motion.length} frames'
                                          : (it.isRaw ? 'RAW' : pcT('Photo')),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: it.isLive ? PcColors.red : PcColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (it.isLive)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: PcColors.red.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(color: PcColors.red.withValues(alpha: 0.45), width: 0.7),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.6,
                                      color: PcColors.red,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
