import 'dart:async';

import 'package:flutter/material.dart';

import 'pc_android_updates.dart';
import 'pc_desktop_bridge.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_widgets.dart';

/// One automatic-update snapshot as reported by the Electron main process
/// (`pc/main.js`): status, current + latest version, download progress.
class PcUpdateState {
  final String status; // idle | checking | downloading | downloaded | up-to-date | error | unsupported
  final String currentVersion;
  final String latestVersion;
  final double percent; // 0..100
  final String message; // short error code (not-found | network | download | unknown)
  final String notes; // "what's new" plain text from the release feed
  final bool manual;

  const PcUpdateState({
    this.status = 'idle',
    this.currentVersion = '',
    this.latestVersion = '',
    this.percent = 0,
    this.message = '',
    this.notes = '',
    this.manual = false,
  });

  factory PcUpdateState.fromMap(Map<String, dynamic> m) {
    final raw = m['percent'];
    return PcUpdateState(
      status: (m['status'] ?? 'idle').toString(),
      currentVersion: (m['currentVersion'] ?? '').toString(),
      latestVersion: (m['latestVersion'] ?? '').toString(),
      percent: raw is num ? raw.toDouble().clamp(0, 100).toDouble() : 0,
      message: (m['message'] ?? '').toString(),
      notes: (m['notes'] ?? '').toString(),
      manual: m['manual'] == true,
    );
  }

  bool get isChecking => status == 'checking';
  bool get isDownloading => status == 'downloading' || status == 'available';
  bool get isDownloaded => status == 'downloaded';
  bool get isAvailable => isDownloading || isDownloaded;
  bool get isUpToDate => status == 'up-to-date';
  bool get isError => status == 'error';
  bool get isUnsupported => status == 'unsupported';
}

/// Polls [PcDesktopBridge] for update state and notifies the shell widgets.
/// Under Electron the main process pushes every change to the preload bridge,
/// so polling the preload snapshot is enough; in a plain browser tab there is
/// no update feed and polling never starts.
class PcUpdates extends ChangeNotifier {
  PcUpdates._();
  static final PcUpdates instance = PcUpdates._();

  static const Duration pollInterval = Duration(milliseconds: 400);
  static const String fallbackVersion = '1.1.10';

  Timer? _poll;
  PcUpdateState _state = const PcUpdateState();
  bool _available = false;
  bool _bannerDismissed = false;
  bool _autoInstall = false; // user pressed "Install now": quit & install once downloaded
  bool _whatsNewPending = false; // startup offer waiting for the shell to show it
  String _promptedVersion = ''; // last version offered in "What's new" this session
  String _signature = '';

  PcUpdateState get state => _state;

  /// True while an "Install now" request waits for the download to finish.
  bool get installingNow => _autoInstall && _state.isAvailable && !_state.isDownloaded;

  /// True when an automatically discovered update still needs its one-time
  /// "What's new" offer (Install now / Later).
  bool get whatsNewPending => _whatsNewPending && _available && _state.isAvailable;

  /// Hands the pending startup offer to the shell exactly once.
  String? consumeWhatsNew() {
    if (!whatsNewPending) return null;
    _whatsNewPending = false;
    return _state.latestVersion;
  }

  /// True when the Electron update bridge is present (installed desktop app or
  /// a test that injected a state through the stub).
  bool get isAvailable => _available;

  String get currentVersion => _state.currentVersion.isEmpty ? fallbackVersion : _state.currentVersion;

  /// Banner is shown while an update is downloading or ready to install.
  bool get showBanner => _available && !_bannerDismissed && _state.isAvailable;

  void start() {
    if (_poll != null) return;
    final map = PcDesktopBridge.instance.getUpdateState();
    if (map == null) return;
    _available = true;
    _apply(map);
    _poll = Timer.periodic(pollInterval, (_) => _sync());
  }

  void _sync() {
    final map = PcDesktopBridge.instance.getUpdateState();
    if (map == null) return;
    _apply(map);
  }

  void _apply(Map<String, dynamic> map) {
    final next = PcUpdateState.fromMap(map);
    final sig =
        '${next.status}|${next.currentVersion}|${next.latestVersion}|${next.percent.toStringAsFixed(0)}|${next.message}|${next.notes}|${next.manual}';
    if (sig == _signature) return;
    final prev = _state;
    _signature = sig;
    _state = next;
    // Show the banner again when an update first appears or finishes
    // downloading; a dismissed banner stays hidden while progress ticks.
    if ((next.isAvailable && !prev.isAvailable) || (next.isDownloaded && !prev.isDownloaded)) {
      _bannerDismissed = false;
    }
    // Background/startup checks offer each new release once with its "what's
    // new" notes and Install now / Later. Manual checks show everything in the
    // Settings dialog instead.
    if (next.isAvailable &&
        next.latestVersion.isNotEmpty &&
        !next.manual &&
        _promptedVersion != next.latestVersion) {
      _promptedVersion = next.latestVersion;
      _whatsNewPending = true;
    }
    if (!next.isAvailable && !next.isDownloaded) _autoInstall = false;
    notifyListeners();
    // "Install now" pressed while the update was still downloading: as soon as
    // the download finishes, quit and install without another click.
    if (_autoInstall && next.isDownloaded) {
      _autoInstall = false;
      PcDesktopBridge.instance.installUpdate();
    }
  }

  /// Quits the app and installs the downloaded update.
  void restartAndInstall() {
    if (!_available || !_state.isDownloaded) return;
    _autoInstall = false;
    PcDesktopBridge.instance.installUpdate();
  }

  /// "Install now": installs immediately when already downloaded, otherwise
  /// finishes the background download and installs (restarting) right away.
  void installNow() {
    if (!_available) return;
    if (_state.isDownloaded) {
      restartAndInstall();
      return;
    }
    if (!_state.isAvailable || _autoInstall) return;
    _autoInstall = true;
    _bannerDismissed = false;
    notifyListeners();
  }

  /// Cancels a pending "Install now" (the download keeps going in background).
  void cancelInstallNow() {
    if (!_autoInstall) return;
    _autoInstall = false;
    notifyListeners();
  }

  /// Manual check (Settings → Check for updates). Shows feedback immediately.
  void checkForUpdates() {
    if (!_available) return;
    _bannerDismissed = false;
    if (!_state.isDownloading && !_state.isDownloaded) {
      _autoInstall = false;
      _state = PcUpdateState(
        status: 'checking',
        currentVersion: _state.currentVersion,
        manual: true,
      );
      _signature = '';
    }
    notifyListeners();
    PcDesktopBridge.instance.checkForUpdates();
  }

  void dismissBanner() {
    _bannerDismissed = true;
    notifyListeners();
  }

  void stop() {
    _poll?.cancel();
    _poll = null;
  }

  /// Test helper: forget everything and cancel polling.
  void debugReset() {
    stop();
    _state = const PcUpdateState();
    _available = false;
    _bannerDismissed = false;
    _autoInstall = false;
    _whatsNewPending = false;
    _promptedVersion = '';
    _signature = '';
  }
}

/// Maps the short error code from the Electron main process to a calm,
/// translated explanation. Unknown/legacy strings never reach the interface.
String pcUpdateErrorText(String code) {
  switch (code) {
    case 'not-found':
      return pcT('No published update was found yet. You are running the newest available version.');
    case 'network':
      return pcT('Couldn\'t reach GitHub. Check your internet connection and try again.');
    case 'download':
      return pcT('The update could not be downloaded. Check your internet connection and try again.');
    default:
      return pcT('Couldn\'t check for updates right now. Please try again later.');
  }
}

/// Short fallback shown under "What's new" when a release carries no notes.
String pcUpdateNotesText(String notes) {
  final cleaned = notes.trim();
  if (cleaned.isEmpty) return pcT('Bug fixes, performance improvements and new features.');
  return cleaned;
}

/// Non-blocking update card shown in the top-right corner of the shell while
/// an update downloads in the background or waits for a restart.
class PcUpdateBanner extends StatelessWidget {
  const PcUpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PcUpdates.instance,
      builder: (context, _) {
        final u = PcUpdates.instance;
        if (!u.showBanner) return const SizedBox.shrink();
        final s = u.state;
        final downloaded = s.isDownloaded;
        final installing = u.installingNow;
        final title = downloaded
            ? '${pcT('Update ready to install')} · v${s.latestVersion}'
            : '${pcT('New update available')} · v${s.latestVersion}';
        final subtitle = downloaded
            ? '${pcT('Restart to finish installing')} v${s.latestVersion}. ${pcT('Your presets, drafts and settings stay untouched.')}'
            : installing
                ? '${pcT('Downloading update…')} ${s.percent.round()} % · ${pcT('Installing as soon as the download finishes.')}'
                : '${pcT('Downloading update…')} ${s.percent.round()} % · ${pcT('It downloads in the background. You can keep editing.')}';
        return Positioned(
          top: 52,
          right: 16,
          child: Material(
            color: Colors.transparent,
            child: Container(
              key: const ValueKey<String>('pc-update-banner'),
              width: 340,
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: BoxDecoration(
                color: PcColors.panelAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: PcColors.accent.withValues(alpha: 0.55)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 26, offset: const Offset(0, 10)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: PcColors.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Icon(
                          downloaded ? Icons.system_update_alt_rounded : Icons.downloading_rounded,
                          size: 17,
                          color: PcColors.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: PcColors.text,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: PcColors.textDim,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (s.isDownloading) ...[
                    const SizedBox(height: 10),
                    PcUpdateProgressBar(value: s.percent / 100),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (downloaded) ...[
                        PcUpdateButton(label: pcT('Later'), onTap: u.dismissBanner),
                        PcUpdateButton(
                          label: pcT('Restart & install'),
                          primary: true,
                          onTap: u.restartAndInstall,
                        ),
                      ] else if (installing)
                        PcUpdateButton(label: pcT('Cancel'), onTap: u.cancelInstallNow)
                      else
                        PcUpdateButton(label: pcT('Hide'), onTap: u.dismissBanner),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Thin amber progress bar used by the banner and the updates dialog.
class PcUpdateProgressBar extends StatelessWidget {
  final double value; // 0..1

  const PcUpdateProgressBar({super.key, required this.value});

  @override
  Widget build(BuildContext context) {
    final v = value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;
    return Container(
      height: 6,
      width: double.infinity,
      decoration: BoxDecoration(
        color: PcColors.inset,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: PcColors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: v,
        heightFactor: 1,
        child: const ColoredBox(color: PcColors.accent),
      ),
    );
  }
}

/// Compact dark button shared by the update banner and dialog.
class PcUpdateButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  const PcUpdateButton({super.key, required this.label, this.onTap, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: primary
                ? (hover && enabled ? PcColors.accentHi : PcColors.accent)
                : (hover && enabled ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: primary ? PcColors.accent : (enabled ? PcColors.border : PcColors.borderSoft),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
              color: primary
                  ? PcColors.accentInk
                  : (enabled ? PcColors.text : PcColors.faint),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the Settings → Check for updates dialog and (optionally) starts a
/// manual check right away.
Future<void> showPcUpdatesDialog(BuildContext context, {bool checkNow = true}) {
  // On Android there is no Electron auto-updater: check GitHub Releases and
  // offer the APK download instead.
  if (PcAndroidUpdates.instance.supported) {
    return showPcAndroidUpdatesDialog(context);
  }
  if (checkNow) PcUpdates.instance.checkForUpdates();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) => const _PcUpdatesDialog(),
  );
}

class _PcUpdatesDialog extends StatelessWidget {
  const _PcUpdatesDialog();

  @override
  Widget build(BuildContext context) {
    final u = PcUpdates.instance;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 440,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14)),
          ],
        ),
        child: ListenableBuilder(
          listenable: u,
          builder: (context, _) {
            final s = u.state;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: PcColors.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Icon(Icons.system_update_alt_rounded, size: 18, color: PcColors.accent),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pcT('Zora Studio updates'),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: PcColors.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${pcT('Installed version')}: v${u.currentVersion}',
                            style: const TextStyle(fontSize: 10.5, color: PcColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                  decoration: BoxDecoration(
                    color: PcColors.inset,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: PcColors.borderSoft),
                  ),
                  child: _statusBody(u, s),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (u.isAvailable)
                      PcUpdateButton(
                        label: pcT('Check again'),
                        onTap: (s.isChecking || s.isDownloading || s.isDownloaded) ? null : u.checkForUpdates,
                      ),
                    if (s.isDownloading)
                      u.installingNow
                          ? PcUpdateButton(label: pcT('Cancel'), onTap: u.cancelInstallNow)
                          : PcUpdateButton(label: pcT('Install now'), primary: true, onTap: u.installNow),
                    if (s.isDownloaded)
                      PcUpdateButton(
                        label: pcT('Restart & install'),
                        primary: true,
                        onTap: u.restartAndInstall,
                      ),
                    PcUpdateButton(label: pcT('Close'), onTap: () => Navigator.of(context).pop()),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _statusBody(PcUpdates u, PcUpdateState s) {
    if (!u.isAvailable || s.isUnsupported) {
      return _statusRow(
        icon: Icons.info_outline_rounded,
        color: PcColors.muted,
        title: pcT('Automatic updates are available in the installed desktop app.'),
      );
    }
    if (s.isChecking) {
      return Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: PcColors.accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              pcT('Checking for updates…'),
              style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w600, color: PcColors.text),
            ),
          ),
        ],
      );
    }
    if (s.isDownloading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.downloading_rounded, size: 16, color: PcColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${pcT('New update available')} · v${s.latestVersion}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: PcColors.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PcUpdateProgressBar(value: s.percent / 100),
          const SizedBox(height: 6),
          Text(
            '${pcT('Downloading update…')} ${s.percent.round()} % · ${pcT('It downloads in the background. You can keep editing.')}',
            style: const TextStyle(fontSize: 10.8, height: 1.4, color: PcColors.textDim),
          ),
          if (u.installingNow) ...[
            const SizedBox(height: 4),
            Text(
              pcT('Installing as soon as the download finishes.'),
              style: const TextStyle(fontSize: 10.8, height: 1.4, color: PcColors.accentHi, fontWeight: FontWeight.w600),
            ),
          ],
          _notesBlock(s),
        ],
      );
    }
    if (s.isDownloaded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(
            icon: Icons.check_circle_rounded,
            color: PcColors.green,
            title: '${pcT('Update ready to install')} · v${s.latestVersion}',
          ),
          const SizedBox(height: 6),
          Text(
            '${pcT('Your presets, drafts and settings stay untouched.')} ${pcT('The update installs automatically when you quit.')}',
            style: const TextStyle(fontSize: 10.8, height: 1.45, color: PcColors.textDim),
          ),
          _notesBlock(s),
        ],
      );
    }
    if (s.isUpToDate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(
            icon: Icons.check_circle_outline_rounded,
            color: PcColors.green,
            title: pcT('You are up to date'),
          ),
          const SizedBox(height: 5),
          Text(
            'Zora Studio v${u.currentVersion}',
            style: const TextStyle(fontSize: 10.8, color: PcColors.textDim),
          ),
        ],
      );
    }
    if (s.isError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(
            icon: Icons.error_outline_rounded,
            color: PcColors.red,
            title: pcT('Update check failed'),
          ),
          const SizedBox(height: 5),
          Text(
            pcUpdateErrorText(s.message),
            style: const TextStyle(fontSize: 10.8, height: 1.4, color: PcColors.textDim),
          ),
        ],
      );
    }
    return _statusRow(
      icon: Icons.cloud_download_outlined,
      color: PcColors.muted,
      title: pcT('Check for the latest version on GitHub.'),
    );
  }

  /// Release notes inside the Settings dialog when the feed provides them.
  Widget _notesBlock(PcUpdateState s) {
    if (s.notes.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pcT('What\'s new'),
            style: const TextStyle(fontSize: 10.3, fontWeight: FontWeight.w700, color: PcColors.muted, letterSpacing: 0.3),
          ),
          const SizedBox(height: 4),
          Text(
            pcUpdateNotesText(s.notes),
            style: const TextStyle(fontSize: 10.8, height: 1.45, color: PcColors.textDim),
          ),
        ],
      ),
    );
  }

  Widget _statusRow({required IconData icon, required Color color, required String title}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w600, color: PcColors.text, height: 1.35),
          ),
        ),
      ],
    );
  }
}

/// Startup "What's new" offer shown as soon as an automatic update check finds
/// a newer release: release notes plus two choices — Install now or Later.
Future<void> showPcWhatsNewDialog(
  BuildContext context, {
  required String version,
  required String notes,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (context) => _PcWhatsNewDialog(version: version, notes: notes),
  );
}

class _PcWhatsNewDialog extends StatelessWidget {
  final String version;
  final String notes;

  const _PcWhatsNewDialog({required this.version, required this.notes});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey<String>('pc-whats-new'),
        width: 460,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14)),
          ],
        ),
        child: ListenableBuilder(
          listenable: PcUpdates.instance,
          builder: (context, _) {
            final downloaded = PcUpdates.instance.state.isDownloaded;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: PcColors.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Icon(Icons.auto_awesome_rounded, size: 17, color: PcColors.accent),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pcT('What\'s new in Zora Studio'),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: PcColors.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${pcT('New update available')} · v$version',
                            style: const TextStyle(fontSize: 10.5, color: PcColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 260),
                  padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                  decoration: BoxDecoration(
                    color: PcColors.inset,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: PcColors.borderSoft),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      pcUpdateNotesText(notes),
                      key: const ValueKey<String>('pc-whats-new-notes'),
                      style: const TextStyle(fontSize: 11.6, height: 1.5, color: PcColors.text),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  downloaded
                      ? '${pcT('Restart to finish installing')}. ${pcT('Your presets, drafts and settings stay untouched.')}'
                      : pcT('It downloads in the background. Zora Studio restarts to finish installing.'),
                  style: const TextStyle(fontSize: 10.5, height: 1.4, color: PcColors.textDim),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    PcUpdateButton(
                      label: pcT('Later'),
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    PcUpdateButton(
                      label: pcT('Install now'),
                      primary: true,
                      onTap: () {
                        Navigator.of(context).pop();
                        PcUpdates.instance.installNow();
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
