import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pc_android_update_models.dart';
import 'pc_android_update_platform.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_updates.dart';

/// True when [latest] is a strictly newer semantic version than [current].
/// Accepts an optional leading `v`/`V` and a `+build` suffix.
bool pcIsNewerVersion(String latest, String current) {
  List<int> parts(String v) {
    final core = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    return core.split('.').map((p) {
      final m = RegExp(r'^\d+').firstMatch(p.trim());
      return m == null ? 0 : (int.tryParse(m.group(0)!) ?? 0);
    }).toList();
  }

  final a = parts(latest);
  final b = parts(current);
  final n = math.max(a.length, b.length);
  for (var i = 0; i < n; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Android update checker: asks the public GitHub Releases API for the newest
/// release and points the user to its APK. Android (outside Play Store) cannot
/// install silently, so the download opens in the device browser and the
/// system installer confirms the update over the installed version.
class PcAndroidUpdates extends ChangeNotifier {
  PcAndroidUpdates._();

  static final PcAndroidUpdates instance = PcAndroidUpdates._();

  /// `idle` | `checking` | `up-to-date` | `available` | `error`
  String status = 'idle';
  PcAndroidRelease? release;
  String errorCode = '';

  bool _manual = false;
  bool _promptPending = false;
  String _promptedVersion = '';

  // Test hooks (reset in debugReset).
  bool? debugOverrideSupported;
  Future<PcAndroidRelease> Function()? debugFetch;
  Future<bool> Function(String url)? debugOpenUrl;
  String? debugCurrentVersion;

  bool get supported => debugOverrideSupported ?? pcAndroidUpdaterSupported();

  String get currentVersion => debugCurrentVersion ?? PcUpdates.fallbackVersion;

  String get latestVersion => release?.version ?? '';

  String get notes => release?.notes ?? '';

  String get downloadUrl => release?.downloadUrl ?? '';

  bool get isChecking => status == 'checking';

  bool get hasUpdate => status == 'available' && release != null;

  bool get isUpToDate => status == 'up-to-date';

  bool get isError => status == 'error';

  /// True when the startup check found a newer release that has not been
  /// offered yet this session.
  bool get promptPending => _promptPending && hasUpdate;

  Future<void> check({bool manual = false}) async {
    if (!supported) return;
    if (isChecking) {
      // A manual check requested while the startup check is in flight: keep
      // the result in the Settings dialog instead of also popping the
      // startup "What's new" offer.
      if (manual) _manual = true;
      return;
    }
    _manual = manual;
    status = 'checking';
    errorCode = '';
    notifyListeners();
    try {
      final next = await (debugFetch ?? pcAndroidFetchLatestRelease)();
      release = next;
      if (pcIsNewerVersion(next.version, currentVersion)) {
        status = 'available';
        if (!_manual && _promptedVersion != next.version) {
          _promptedVersion = next.version;
          _promptPending = true;
        }
      } else {
        status = 'up-to-date';
      }
    } on PcAndroidUpdateException catch (e) {
      errorCode = e.code;
      status = 'error';
    } catch (_) {
      errorCode = 'unknown';
      status = 'error';
    }
    notifyListeners();
  }

  /// Background check run once when the Android app starts; errors stay silent.
  Future<void> checkOnStartup() => check(manual: false);

  /// Hands the pending startup offer to the shell exactly once.
  PcAndroidRelease? consumePrompt() {
    if (!promptPending) return null;
    _promptPending = false;
    return release;
  }

  /// Opens the APK download URL in the device browser. Returns false when no
  /// browser could be opened.
  Future<bool> openDownload() async {
    final url = downloadUrl;
    if (url.isEmpty) return false;
    return (debugOpenUrl ?? pcAndroidOpenUrl)(url);
  }

  void debugReset() {
    status = 'idle';
    release = null;
    errorCode = '';
    _manual = false;
    _promptPending = false;
    _promptedVersion = '';
    debugOverrideSupported = null;
    debugFetch = null;
    debugOpenUrl = null;
    debugCurrentVersion = null;
  }
}

const BoxDecoration _dialogDecoration = BoxDecoration(
  color: PcColors.panel,
  borderRadius: BorderRadius.all(Radius.circular(8)),
  border: Border.fromBorderSide(BorderSide(color: PcColors.border)),
);

final List<BoxShadow> _dialogShadow = [
  BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14)),
];

Widget _dialogHeader({required IconData icon, required String title, required String subtitle}) {
  return Row(
    children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: PcColors.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Icon(icon, size: 18, color: PcColors.accent),
      ),
      const SizedBox(width: 11),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: PcColors.text),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 10.5, color: PcColors.muted),
            ),
          ],
        ),
      ),
    ],
  );
}

Widget _insetBox(Widget child) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
    decoration: BoxDecoration(
      color: PcColors.inset,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: PcColors.borderSoft),
    ),
    child: child,
  );
}

Widget _notesBox(String notes) {
  return Container(
    width: double.infinity,
    constraints: const BoxConstraints(maxHeight: 180),
    padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
    decoration: BoxDecoration(
      color: PcColors.canvas,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: PcColors.borderSoft),
    ),
    child: SingleChildScrollView(
      child: Text(
        pcUpdateNotesText(notes),
        key: const ValueKey<String>('pc-android-update-notes'),
        style: const TextStyle(fontSize: 11.4, height: 1.45, color: PcColors.textDim),
      ),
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

Widget _openFailedText() {
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      pcT('Couldn\'t open the browser. Open the GitHub release page and download the APK manually.'),
      style: const TextStyle(fontSize: 10.8, height: 1.4, color: PcColors.red),
    ),
  );
}

const TextStyle _bodyTextStyle = TextStyle(fontSize: 10.8, height: 1.45, color: PcColors.textDim);

const TextStyle _labelStyle = TextStyle(
  fontSize: 10.3,
  fontWeight: FontWeight.w700,
  color: PcColors.muted,
  letterSpacing: 0.3,
);

/// Opens the Android "Check for updates" dialog (Settings menu / start screen)
/// and starts a fresh GitHub check right away.
Future<void> showPcAndroidUpdatesDialog(BuildContext context) {
  final u = PcAndroidUpdates.instance;
  if (!u.isChecking) unawaited(u.check(manual: true));
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (_) => const _PcAndroidUpdatesDialog(),
  );
}

class _PcAndroidUpdatesDialog extends StatefulWidget {
  const _PcAndroidUpdatesDialog();

  @override
  State<_PcAndroidUpdatesDialog> createState() => _PcAndroidUpdatesDialogState();
}

class _PcAndroidUpdatesDialogState extends State<_PcAndroidUpdatesDialog> {
  bool _openFailed = false;

  Future<void> _download() async {
    final ok = await PcAndroidUpdates.instance.openDownload();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _openFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = PcAndroidUpdates.instance;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey<String>('pc-android-updates-dialog'),
        width: 440,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        decoration: _dialogDecoration.copyWith(boxShadow: _dialogShadow),
        child: ListenableBuilder(
          listenable: u,
          builder: (context, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dialogHeader(
                  icon: Icons.system_update_alt_rounded,
                  title: pcT('Zora Studio updates'),
                  subtitle: '${pcT('Installed version')}: v${u.currentVersion}',
                ),
                const SizedBox(height: 14),
                _insetBox(_body(u)),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (!u.isChecking && u.status != 'idle')
                      PcUpdateButton(
                        label: pcT('Check again'),
                        onTap: () {
                          setState(() => _openFailed = false);
                          unawaited(u.check(manual: true));
                        },
                      ),
                    if (u.hasUpdate)
                      PcUpdateButton(
                        key: const ValueKey<String>('pc-android-download'),
                        label: pcT('Download APK'),
                        primary: true,
                        onTap: _download,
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

  Widget _body(PcAndroidUpdates u) {
    if (u.isChecking || u.status == 'idle') {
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
    if (u.hasUpdate) {
      final rel = u.release!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(
            icon: Icons.system_update_alt_rounded,
            color: PcColors.accent,
            title: '${pcT('New update available')} — v${rel.version}',
          ),
          const SizedBox(height: 6),
          Text(
            pcT('Download in your browser, then confirm installation on your device. '
                'Your presets, drafts and photos stay untouched.'),
            style: _bodyTextStyle,
          ),
          if (rel.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(pcT('What\'s new'), style: _labelStyle),
            const SizedBox(height: 4),
            _notesBox(rel.notes),
          ],
          if (_openFailed) _openFailedText(),
        ],
      );
    }
    if (u.isUpToDate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(icon: Icons.check_circle_outline_rounded, color: PcColors.green, title: pcT('You are up to date')),
          const SizedBox(height: 5),
          Text('Zora Studio v${u.currentVersion}', style: _bodyTextStyle),
        ],
      );
    }
    if (u.isError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statusRow(icon: Icons.error_outline_rounded, color: PcColors.red, title: pcT('Update check failed')),
          const SizedBox(height: 5),
          Text(pcUpdateErrorText(u.errorCode), style: _bodyTextStyle),
        ],
      );
    }
    return _statusRow(
      icon: Icons.cloud_download_outlined,
      color: PcColors.muted,
      title: pcT('Check for the latest version on GitHub.'),
    );
  }
}

/// Startup "What's new" offer shown on Android when the background check finds
/// a newer release: release notes plus Later / Download APK.
Future<void> showPcAndroidWhatsNewDialog(
  BuildContext context, {
  required PcAndroidRelease release,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => _PcAndroidWhatsNewDialog(release: release),
  );
}

class _PcAndroidWhatsNewDialog extends StatefulWidget {
  final PcAndroidRelease release;

  const _PcAndroidWhatsNewDialog({required this.release});

  @override
  State<_PcAndroidWhatsNewDialog> createState() => _PcAndroidWhatsNewDialogState();
}

class _PcAndroidWhatsNewDialogState extends State<_PcAndroidWhatsNewDialog> {
  bool _openFailed = false;

  Future<void> _download() async {
    final ok = await PcAndroidUpdates.instance.openDownload();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _openFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rel = widget.release;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey<String>('pc-android-whats-new'),
        width: 460,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        decoration: _dialogDecoration.copyWith(boxShadow: _dialogShadow),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dialogHeader(
              icon: Icons.auto_awesome_rounded,
              title: pcT('What\'s new in Zora Studio'),
              subtitle: '${pcT('New update available')} — v${rel.version}',
            ),
            const SizedBox(height: 14),
            _insetBox(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220, minHeight: 48),
                    child: SingleChildScrollView(
                      child: Text(
                        pcUpdateNotesText(rel.notes),
                        key: const ValueKey<String>('pc-android-whats-new-notes'),
                        style: const TextStyle(fontSize: 11.6, height: 1.5, color: PcColors.text),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              pcT('Download in your browser, then confirm installation on your device. '
                  'Your presets, drafts and photos stay untouched.'),
              style: const TextStyle(fontSize: 10.5, height: 1.4, color: PcColors.textDim),
            ),
            if (_openFailed) _openFailedText(),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                PcUpdateButton(label: pcT('Later'), onTap: () => Navigator.of(context).pop()),
                PcUpdateButton(
                  key: const ValueKey<String>('pc-android-whats-new-download'),
                  label: pcT('Download APK'),
                  primary: true,
                  onTap: _download,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
