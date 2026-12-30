import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/services/export_service.dart';
import 'pc_desktop_bridge.dart';
import 'pc_layout.dart';
import 'pc_models.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_widgets.dart';

/// One photo queued for a batch export, with the exact look and cropped
/// output dimensions that will be rendered.
class PcBatchItem {
  final PcPhoto photo;
  final ToneAdjustments adj;
  final ({int w, int h})? dims;

  const PcBatchItem({required this.photo, required this.adj, this.dims});
}

/// Batch export: renders every queued photo at full quality on this machine
/// and writes the files into one chosen folder (Electron), falling back to one
/// save dialog / download per photo in a plain browser tab.
class PcBatchExportDialog extends StatefulWidget {
  final List<PcBatchItem> items;

  const PcBatchExportDialog({super.key, required this.items});

  @override
  State<PcBatchExportDialog> createState() => _PcBatchExportDialogState();
}

class _PcBatchExportDialogState extends State<PcBatchExportDialog> {
  String _format = 'jpeg';
  double _quality = 90;
  int _longEdge = 2048; // 0 = original (cropped) size, up to 3840 px
  String? _folder;
  bool _makeFolder = false; // opt-in: create a "Zora Export" subfolder
  bool _busy = false;
  bool _finished = false;
  int _index = 0;
  int _doneCount = 0;
  int _failed = 0;
  String _stage = '';

  /// Name of the optional subfolder created inside the chosen destination.
  static const String exportFolderName = 'Zora Export';

  String get _ext => _format == 'png' ? 'png' : 'jpg';
  String get _mime => _format == 'png' ? 'image/png' : 'image/jpeg';

  /// Folder exports actually land in: the destination itself, or a
  /// [exportFolderName] subfolder inside it when the checkbox is ticked.
  String? get _targetFolder {
    final f = _folder;
    if (f == null) return null;
    if (!_makeFolder) return f;
    if (f.endsWith('\\') || f.endsWith('/')) return '$f$exportFolderName';
    final sep = f.contains('\\') ? '\\' : '/';
    return '$f$sep$exportFolderName';
  }

  void _toggleMakeFolder() {
    if (_busy || _folder == null) return;
    setState(() {
      _makeFolder = !_makeFolder;
      _finished = false;
      _note = null;
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _chooseFolder() {
    final picked = PcDesktopBridge.instance.chooseExportFolder();
    if (!mounted) return;
    setState(() {
      _folder = picked;
      // Creating a subfolder only makes sense inside a chosen destination.
      if (picked == null) _makeFolder = false;
      _note = null;
      _finished = false;
    });
    if (picked == null) {
      // Either cancelled or running in a plain browser tab where no native
      // folder picker exists — exports still work via per-file save dialogs.
      _toastInline(pcT('No folder chosen — each photo will ask where to save.'));
    }
  }

  String? _note;

  void _toastInline(String msg) {
    setState(() => _note = msg);
  }

  String _uniqueBase(String base, Map<String, int> used) {
    final n = (used[base] ?? 0) + 1;
    used[base] = n;
    return n == 1 ? base : '$base-$n';
  }

  Future<void> _run() async {
    if (_busy || widget.items.isEmpty) return;
    setState(() {
      _busy = true;
      _finished = false;
      _doneCount = 0;
      _failed = 0;
      _index = 0;
      _note = null;
      _stage = '';
    });
    final used = <String, int>{};
    for (var i = 0; i < widget.items.length; i++) {
      if (!mounted) return;
      final item = widget.items[i];
      setState(() {
        _index = i;
        _stage = '${item.photo.name} · ${i + 1} / ${widget.items.length}';
      });
      // Let the progress row paint before each CPU render starts.
      await Future<void>.delayed(const Duration(milliseconds: 24));
      try {
        final bytes = await renderPcExport(
          photo: item.photo,
          adj: item.adj,
          longEdge: _longEdge <= 0 ? null : _longEdge,
          format: _format,
          quality: _quality.round(),
        );
        if (bytes == null || bytes.isEmpty) throw StateError('The photo could not be decoded');
        final filename = '${_uniqueBase(exportBaseName(item.photo), used)}.$_ext';
        var written = false;
        final folder = _targetFolder;
        if (folder != null) {
          // Electron writes straight into the chosen folder (or its export
          // subfolder); the stub in tests records the bytes so the flow can
          // be verified offline.
          written = PcDesktopBridge.instance.writeExportFile(
            filename,
            base64Encode(bytes),
            _makeFolder ? exportFolderName : '',
          );
        }
        if (!written) {
          await ExportService.saveBytes(bytes, filename: filename, mime: _mime, toGallery: PcLayout.exportToGallery);
        }
        _doneCount++;
      } catch (_) {
        _failed++;
      }
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    final savedTo = _targetFolder;
    setState(() {
      _busy = false;
      _finished = true;
      _stage = '';
      _note = PcLayout.exportToGallery
          ? pcT('Saved to your gallery in the Zora album.')
          : savedTo == null
              ? pcT('Each finished file was sent to its own save dialog.')
              : '${pcT('Saved to')} $savedTo';
    });
  }

  Widget _row(String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: pcLabel.copyWith(fontWeight: FontWeight.w600, color: PcColors.textDim)),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  String? get _firstOutText {
    if (widget.items.isEmpty) return null;
    final d = widget.items.first.dims;
    if (d == null) return null;
    if (_longEdge <= 0) return '${d.w} × ${d.h} px';
    final cur = d.w > d.h ? d.w : d.h;
    if (cur <= 0) return '${d.w} × ${d.h} px';
    final s = _longEdge / cur;
    return '${(d.w * s).round()} × ${(d.h * s).round()} px';
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final total = n == 0 ? 1 : n;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.all(PcLayout.isMobilePlatform ? 14 : 24),
      child: Container(
        width: 520,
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
                    child: const Icon(Icons.burst_mode_outlined, size: 17, color: PcColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pcT('Batch export'),
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, letterSpacing: 0.1),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$n ${n == 1 ? pcT('photo') : pcT('photos')}  ·  ${pcT('rendered offline on this PC')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: PcColors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: pcT('Close'),
                    onPressed: _busy ? null : () => Navigator.of(context).pop(_finished),
                    icon: const Icon(Icons.close_rounded, size: 18, color: PcColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _row(
                    pcT('Format'),
                    PcSegmented<String>(
                      options: const ['jpeg', 'png'],
                      selected: _format,
                      labelOf: (v) => v == 'png' ? pcT('PNG · lossless') : pcT('JPEG · camera-ready'),
                      onSelected: _busy
                          ? (_) {}
                          : (v) => setState(() {
                                _format = v;
                                _finished = false;
                              }),
                    ),
                  ),
                  if (_format == 'jpeg')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: PcSlider(
                        label: pcT('Quality'),
                        value: _quality,
                        min: 60,
                        max: 100,
                        defaultValue: 90,
                        step: 1,
                        format: (v) => v.round().toString(),
                        onChangeStart: () {},
                        onChanged: _busy ? (_) {} : (v) => setState(() => _quality = v),
                      ),
                    ),
                  const SizedBox(height: 8),
                  _row(
                    pcT('Size'),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PcSegmented<int>(
                          options: const [0, 2048, 3840],
                          selected: _longEdge,
                          labelOf: (v) => v == 0 ? pcT('Original') : '$v px',
                          onSelected: _busy
                              ? (_) {}
                              : (v) => setState(() {
                                    _longEdge = v;
                                    _finished = false;
                                  }),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _firstOutText == null
                              ? pcT('Output size follows each photo and its crop.')
                              : '${pcT('First photo')}: $_firstOutText',
                          style: const TextStyle(fontSize: 10.8, color: PcColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(
                            pcT('Destination'),
                            style: pcLabel.copyWith(fontWeight: FontWeight.w600, color: PcColors.textDim),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            PcLayout.exportToGallery
                                ? pcT('Gallery · Zora album')
                                : (_targetFolder ?? pcT('Ask where to save each file')),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.2,
                              color: (PcLayout.exportToGallery || _folder != null)
                                  ? PcColors.accentHi
                                  : PcColors.muted,
                              fontWeight: (PcLayout.exportToGallery || _folder != null)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (!PcLayout.exportToGallery) ...[
                          const SizedBox(width: 8),
                          _BatchButton(
                            key: const ValueKey<String>('pc-batch-choose-folder'),
                            label: pcT('Choose folder…'),
                            primary: false,
                            onTap: _busy ? null : _chooseFolder,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (PcLayout.exportToGallery)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        pcT('Every finished photo is saved to your gallery in the Zora album.'),
                        style: const TextStyle(fontSize: 10.4, height: 1.4, color: PcColors.faint),
                      ),
                    ),
                  if (!PcLayout.exportToGallery && _folder == null && _note == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        pcT('Pick a folder once and every photo lands there, or leave it empty to choose a location per photo.'),
                        style: const TextStyle(fontSize: 10.4, height: 1.4, color: PcColors.faint),
                      ),
                    ),
                  // Opt-in export folder (unchecked by default): a normal tick
                  // box aligned with the destination value column.
                  if (!PcLayout.exportToGallery)
                    Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(width: 92),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: Checkbox(
                                      key: const ValueKey<String>('pc-batch-make-folder'),
                                      value: _makeFolder && _folder != null,
                                      onChanged: (_busy || _folder == null)
                                          ? null
                                          : (v) => setState(() {
                                                _makeFolder = v ?? false;
                                                _finished = false;
                                                _note = null;
                                              }),
                                      activeColor: PcColors.accent,
                                      checkColor: PcColors.accentInk,
                                      side: BorderSide(
                                        color: _folder == null ? PcColors.borderSoft : PcColors.border,
                                        width: 1.4,
                                      ),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: (_busy || _folder == null) ? null : _toggleMakeFolder,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 3),
                                        child: Text(
                                          pcT('Create a "Zora Export" folder'),
                                          style: TextStyle(
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w600,
                                            color: _folder == null ? PcColors.faint : PcColors.textDim,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_folder == null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    pcT('Choose a destination folder first to create the export folder.'),
                                    style: const TextStyle(fontSize: 10.2, height: 1.35, color: PcColors.faint),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_note != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _note!,
                        key: const ValueKey<String>('pc-batch-note'),
                        style: const TextStyle(fontSize: 10.6, height: 1.35, color: PcColors.textDim),
                      ),
                    ),
                  if (_finished)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: PcColors.green.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: PcColors.green.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _failed == 0 ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded,
                              size: 16,
                              color: _failed == 0 ? PcColors.green : PcColors.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _failed == 0
                                    ? '${pcT('Exported')} $_doneCount / $n'
                                    : '${pcT('Exported')} $_doneCount / $n · ${pcT('Failed')} $_failed',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _failed == 0 ? PcColors.green : PcColors.accentHi,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_busy)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: (_index + 0.5) / total,
                              minHeight: 4,
                              backgroundColor: PcColors.inset,
                              color: PcColors.accent,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '${pcT('Exporting')} ${_index + 1} / $n  ·  $_stage',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: PcColors.textDim),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!_finished)
                    _BatchButton(
                      label: pcT('Cancel'),
                      primary: false,
                      onTap: _busy ? null : () => Navigator.of(context).pop(false),
                    )
                  else
                    _BatchButton(
                      label: pcT('Done'),
                      primary: true,
                      icon: Icons.check_rounded,
                      onTap: () => Navigator.of(context).pop(true),
                    ),
                  const SizedBox(width: 8),
                  if (!_finished)
                    _BatchButton(
                      key: const ValueKey<String>('pc-batch-export-run'),
                      label: n == 1 ? '${pcT('Export')} 1 ${pcT('photo')}' : '${pcT('Export')} $n ${pcT('photos')}',
                      primary: true,
                      icon: Icons.save_alt_rounded,
                      onTap: _busy || n == 0 ? null : () => _run(),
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

class _BatchButton extends StatelessWidget {
  final String label;
  final bool primary;
  final IconData? icon;
  final VoidCallback? onTap;

  const _BatchButton({super.key, required this.label, required this.primary, this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final bg = !enabled
        ? PcColors.panelAlt
        : primary
            ? PcColors.accent
            : PcColors.panelAlt;
    final fg = !enabled
        ? PcColors.faint
        : primary
            ? PcColors.accentInk
            : PcColors.textDim;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: hover && enabled && !primary ? PcColors.border : bg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: primary && enabled ? PcColors.accent : PcColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: fg),
                const SizedBox(width: 6),
              ],
              Text(label, style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}
