import 'package:flutter/material.dart';

import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_updates.dart';
import 'pc_widgets.dart';

/// One row in a desktop menu (File / Settings).
class PcMenuEntry {
  final String label;
  final IconData? icon;
  final String? shortcut;
  final bool checked;
  final bool header;
  final bool divider;
  final VoidCallback? onTap;

  const PcMenuEntry({
    this.label = '',
    this.icon,
    this.shortcut,
    this.checked = false,
    this.header = false,
    this.divider = false,
    this.onTap,
  });

  static const PcMenuEntry sep = PcMenuEntry(divider: true);
}

/// Compact Krita/Lightroom-style menu trigger with a dark popup list.
/// When [icon] is set the trigger is a square icon button instead of a text
/// label — used by the compact Android header so the same entries stay one
/// tap away on phones.
class PcMenuButton extends StatelessWidget {
  final String label;
  final List<PcMenuEntry> entries;
  final IconData? icon;
  final String? tooltip;

  const PcMenuButton({super.key, required this.label, required this.entries, this.icon, this.tooltip});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 2),
      color: PcColors.panelAlt,
      surfaceTintColor: Colors.transparent,
      elevation: 14,
      constraints: const BoxConstraints(minWidth: 230),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: const BorderSide(color: PcColors.border),
      ),
      itemBuilder: (context) => [
        for (var i = 0; i < entries.length; i++) _menuItem(entries[i], i),
      ],
      onSelected: (i) {
        if (i < 0 || i >= entries.length) return;
        entries[i].onTap?.call();
      },
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) {
          if (icon != null) {
            return Tooltip(
              message: tooltip ?? pcT(label),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Icon(icon, size: 21, color: hover ? PcColors.text : PcColors.textDim),
              ),
            );
          }
          return Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hover ? Colors.white.withValues(alpha: 0.055) : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              pcT(label),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: hover ? PcColors.text : PcColors.textDim,
                height: 1.1,
              ),
            ),
          );
        },
      ),
    );
  }

}

PopupMenuEntry<int> _menuItem(PcMenuEntry e, int index) {
  if (e.divider) {
    return const PopupMenuItem<int>(
      enabled: false,
      height: 9,
      padding: EdgeInsets.symmetric(horizontal: 10),
      child: Divider(height: 1, color: PcColors.borderSoft),
    );
  }
  if (e.header) {
    return PopupMenuItem<int>(
      enabled: false,
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Text(
        pcT(e.label).toUpperCase(),
        style: pcOverline.copyWith(fontSize: 8.2, letterSpacing: 1.2, color: PcColors.faint),
      ),
    );
  }
  final enabled = e.onTap != null;
  return PopupMenuItem<int>(
    value: index,
    enabled: enabled,
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      children: [
        SizedBox(
          width: 18,
          child: e.checked
              ? const Icon(Icons.check_rounded, size: 13, color: PcColors.accent)
              : (e.icon != null
                  ? Icon(e.icon, size: 14, color: enabled ? PcColors.textDim : PcColors.faint)
                  : const SizedBox.shrink()),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            pcT(e.label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.8,
              fontWeight: e.checked ? FontWeight.w700 : FontWeight.w500,
              color: enabled ? (e.checked ? PcColors.accentHi : PcColors.text) : PcColors.faint,
              height: 1.15,
            ),
          ),
        ),
        if (e.shortcut != null) ...[
          const SizedBox(width: 16),
          Text(
            e.shortcut!,
            style: const TextStyle(fontSize: 9.8, color: PcColors.faint, fontWeight: FontWeight.w500),
          ),
        ],
      ],
    ),
  );
}

/// Opens a dark desktop context menu at [globalPosition] and invokes the
/// chosen entry's [PcMenuEntry.onTap].
Future<void> showPcContextMenu(
  BuildContext context, {
  required Offset globalPosition,
  required List<PcMenuEntry> entries,
}) async {
  if (entries.isEmpty) return;
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  final box = overlay.context.findRenderObject() as RenderBox?;
  final local = box == null ? globalPosition : box.globalToLocal(globalPosition);
  final size = box?.size ?? MediaQuery.sizeOf(context);
  final selected = await showMenu<int>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(local.dx, local.dy, 0, 0),
      Offset.zero & size,
    ),
    color: PcColors.panelAlt,
    surfaceTintColor: Colors.transparent,
    elevation: 14,
    constraints: const BoxConstraints(minWidth: 210),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(5),
      side: const BorderSide(color: PcColors.border),
    ),
    items: [for (var i = 0; i < entries.length; i++) _menuItem(entries[i], i)],
  );
  if (selected == null || selected < 0 || selected >= entries.length) return;
  entries[selected].onTap?.call();
}

/// Compact inline dropdown used inside develop panels (colour-grading mode,
/// vignette style). [options] are translation keys passed through [pcT].
class PcMiniDropdown extends StatelessWidget {
  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final String? tooltip;
  final double width;

  const PcMiniDropdown({
    super.key,
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
    this.tooltip,
    this.width = 0,
  });

  @override
  Widget build(BuildContext context) {
    final idx = selectedIndex.clamp(0, options.length - 1);
    final label = pcT(options[idx]);
    return PopupMenuButton<int>(
      tooltip: tooltip == null ? '' : pcT(tooltip!),
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      color: PcColors.panelAlt,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: const BorderSide(color: PcColors.border),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  child: i == idx
                      ? const Icon(Icons.check_rounded, size: 12, color: PcColors.accent)
                      : null,
                ),
                const SizedBox(width: 5),
                Text(
                  pcT(options[i]),
                  style: TextStyle(
                    fontSize: 11.4,
                    fontWeight: i == idx ? FontWeight.w700 : FontWeight.w500,
                    color: i == idx ? PcColors.accentHi : PcColors.text,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        width: width <= 0 ? null : width,
        height: 22,
        padding: const EdgeInsets.only(left: 7, right: 3),
        decoration: BoxDecoration(
          color: PcColors.inset,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: PcColors.borderSoft),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9.4,
                  fontWeight: FontWeight.w600,
                  color: PcColors.textDim,
                  height: 1.1,
                ),
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded, size: 15, color: PcColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Language + behaviour + about entries shared by both screens' Settings menu.
List<PcMenuEntry> pcSettingsMenuEntries({VoidCallback? onAbout, VoidCallback? onCheckUpdates}) {
  final s = PcSettings.instance;
  return [
    const PcMenuEntry(label: 'Language', header: true),
    PcMenuEntry(
      label: 'English',
      checked: s.language == 'en',
      onTap: () => s.setLanguage('en'),
    ),
    PcMenuEntry(
      label: 'Slovenčina',
      checked: s.language == 'sk',
      onTap: () => s.setLanguage('sk'),
    ),
    PcMenuEntry(
      label: 'Čeština',
      checked: s.language == 'cs',
      onTap: () => s.setLanguage('cs'),
    ),
    PcMenuEntry.sep,
    PcMenuEntry(
      label: 'Show start screen on launch',
      checked: s.showStartOnLaunch,
      onTap: () => s.setShowStartOnLaunch(!s.showStartOnLaunch),
    ),
    if (s.hiddenSamples.isNotEmpty)
      PcMenuEntry(
        label: 'Restore sample photos',
        icon: Icons.restore_rounded,
        onTap: () => s.restoreSamples(),
      ),
    if (onCheckUpdates != null || onAbout != null) ...[
      PcMenuEntry.sep,
      if (onCheckUpdates != null)
        PcMenuEntry(label: 'Check for updates…', icon: Icons.system_update_alt_rounded, onTap: onCheckUpdates),
      if (onAbout != null)
        PcMenuEntry(label: 'About Zora Studio', icon: Icons.info_outline_rounded, onTap: onAbout),
    ],
  ];
}

Future<void> showPcAboutDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 430,
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: PcColors.inset,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: PcColors.accent, width: 1.2),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Z',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: PcColors.accent, height: 1),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Zora Studio',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: PcColors.text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${pcT('Version')} ${PcUpdates.instance.currentVersion} · ${pcT('offline-first photo suite')}',
                        style: const TextStyle(fontSize: 10.5, color: PcColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              pcT('Lightroom-style develop · 49 presets · exports up to 4K, free forever. No accounts, no ads, no servers.'),
              style: const TextStyle(fontSize: 12, height: 1.5, color: PcColors.textDim),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: _DialogButton(label: pcT('OK'), primary: true, onTap: () => Navigator.of(context).pop()),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Shared dark confirmation dialog (delete preset, delete draft, …).
/// Resolves to true only when the user confirms.
Future<bool> pcShowConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  IconData icon = Icons.help_outline_rounded,
  bool danger = false,
}) async {
  final res = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 400,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: (danger ? PcColors.red : PcColors.accent).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Icon(icon, size: 16, color: danger ? PcColors.red : PcColors.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: PcColors.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(fontSize: 11.8, height: 1.5, color: PcColors.textDim),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _DialogButton(
                  label: cancelLabel ?? pcT('Cancel'),
                  onTap: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(width: 8),
                _DialogButton(
                  label: confirmLabel,
                  primary: true,
                  danger: danger,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return res == true;
}

class _DialogButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool danger;

  const _DialogButton({required this.label, required this.onTap, this.primary = false, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final base = danger ? PcColors.red : PcColors.accent;
    final hi = danger ? const Color(0xFFE58980) : PcColors.accentHi;
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: primary
                ? (hover ? hi : base)
                : (hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: primary ? base : PcColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.8,
              fontWeight: FontWeight.w700,
              color: primary ? (danger ? Colors.white : PcColors.accentInk) : PcColors.text,
            ),
          ),
        ),
      ),
    );
  }
}
