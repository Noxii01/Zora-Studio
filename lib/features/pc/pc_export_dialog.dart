import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/services/export_service.dart';
import 'pc_layout.dart';
import 'pc_live_export.dart';
import 'pc_models.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_widgets.dart';

/// Export sheet: renders the complete look at full resolution on this PC and
/// saves the result through the same offline export path as the rest of
/// Zora. Every export is also kept in My Photos (the filmstrip updates).
class PcExportDialog extends StatefulWidget {
  final PcPhoto photo;
  final ToneAdjustments adj;
  final ({int w, int h})? dims;

  /// Edited Live Photo frames in playback order and their display durations.
  /// Non-empty only when the project's Live Photo timeline is active, which
  /// adds the animated GIF export option alongside the still JPEG / PNG.
  final List<Uint8List> liveFrames;
  final List<int> liveDurationsMs;

  const PcExportDialog({
    super.key,
    required this.photo,
    required this.adj,
    this.dims,
    this.liveFrames = const [],
    this.liveDurationsMs = const [],
  });

  @override
  State<PcExportDialog> createState() => _PcExportDialogState();
}

class _PcExportDialogState extends State<PcExportDialog> {
  final TextEditingController _name = TextEditingController();
  String _format = 'jpeg';
  double _quality = 90;
  int _longEdge = 0; // 0 = original
  bool _busy = false;
  String _stage = '';
  String? _error;
  String? _done;

  bool get _hasLive => widget.liveFrames.length > 1;

  @override
  void initState() {
    super.initState();
    _name.text = exportBaseName(widget.photo);
    if (_hasLive) _format = 'gif';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _ext => _format == 'png' ? 'png' : (_format == 'gif' ? 'gif' : 'jpg');

  ({int w, int h})? get _outDims {
    final d = widget.dims;
    if (d == null) return null;
    if (_longEdge <= 0) return d;
    final cur = math.max(d.w, d.h);
    if (cur <= 0) return d;
    final s = _longEdge / cur;
    return (w: (d.w * s).round().clamp(1, 16384), h: (d.h * s).round().clamp(1, 16384));
  }

  Future<void> _export() async {
    if (_busy) return;
    final base = sanitizeExportName(_name.text);
    if (base.isEmpty) {
      setState(() => _error = 'Enter a file name.');
      return;
    }
    if (_name.text != base) _name.text = base;
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
      _stage = _format == 'gif'
          ? 'Rendering animated GIF…'
          : 'Rendering full-resolution file…';
    });
    // Let the progress state paint before the CPU render starts.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    try {
      final Uint8List? bytes;
      if (_format == 'gif') {
        bytes = await renderPcLiveGif(
          frames: widget.liveFrames,
          durationsMs: widget.liveDurationsMs,
          adj: widget.adj,
          longEdge: _longEdge <= 0 ? 720 : _longEdge.clamp(120, 1080),
        );
      } else {
        bytes = await renderPcExport(
          photo: widget.photo,
          adj: widget.adj,
          longEdge: _longEdge <= 0 ? null : _longEdge,
          format: _format,
          quality: _quality.round(),
        );
      }
      if (bytes == null || bytes.isEmpty) throw StateError('The photo could not be decoded');
      final data = bytes;
      if (!mounted) return;
      final filename = '$base.$_ext';
      setState(() => _stage = 'Saving $filename…');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await ExportService.saveBytes(
        data,
        filename: filename,
        mime: _format == 'png'
            ? 'image/png'
            : (_format == 'gif' ? 'image/gif' : 'image/jpeg'),
        toGallery: PcLayout.exportToGallery,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = '';
        _done = '$filename  ·  ${formatBytes(data.length)}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = '';
        _error = 'Export failed: $e';
      });
    }
  }

  Widget _row(String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 96, child: Text(label, style: pcLabel.copyWith(fontWeight: FontWeight.w600, color: PcColors.textDim))),
          Expanded(child: child),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final out = _outDims;
    final gif = _format == 'gif' && _hasLive;
    final outText = gif
        ? '${widget.liveFrames.length} frames  ·  long edge ${_longEdge <= 0 ? 720 : _longEdge} px'
        : (out == null
            ? (_longEdge <= 0 ? 'Original size' : 'Long edge $_longEdge px')
            : '${out.w} × ${out.h} px  ·  ${(out.w * out.h / 1e6).toStringAsFixed(1)} MP');
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.all(PcLayout.isMobilePlatform ? 14 : 24),
      child: Container(
        width: 500,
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
            // Header
            Container(
              color: PcColors.bar,
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: PcColors.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(5)),
                    child: const Icon(Icons.save_alt_rounded, size: 16, color: PcColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Export', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, letterSpacing: 0.1)),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.photo.name}  ·  full-resolution render on this PC',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: PcColors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _busy ? null : () => Navigator.of(context).pop(_done != null),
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
                    'File name',
                    TextField(
                      controller: _name,
                      enabled: !_busy,
                      style: const TextStyle(fontSize: 12.5, color: PcColors.text, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        isDense: true,
                        suffixText: '.$_ext',
                        suffixStyle: const TextStyle(fontSize: 12, color: PcColors.muted),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                      ),
                      onSubmitted: (_) => _busy ? null : _export(),
                    ),
                  ),
                  _row(
                    'Format',
                    PcSegmented<String>(
                      options: ['jpeg', 'png', if (_hasLive) 'gif'],
                      selected: _format,
                      labelOf: (v) => v == 'png'
                          ? pcT('PNG · lossless')
                          : (v == 'gif' ? pcT('GIF · live motion') : pcT('JPEG · camera-ready')),
                      onSelected: _busy
                          ? (_) {}
                          : (v) => setState(() {
                                _format = v;
                                if (v == 'gif' && _longEdge > 1080) _longEdge = 0;
                                _done = null;
                              }),
                    ),
                  ),
                  if (_format == 'jpeg')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: PcSlider(
                        label: 'Quality',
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
                    'Size',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PcSegmented<int>(
                          options: gif ? const [0, 720, 1080] : const [0, 2048, 3840],
                          selected: gif && _longEdge > 1080 ? 0 : _longEdge,
                          labelOf: (v) => gif
                              ? (v == 0 ? '720 px' : '$v px')
                              : (v == 0 ? 'Original' : (v == 2048 ? '2048 px' : '3840 px')),
                          onSelected: _busy
                              ? (_) {}
                              : (v) => setState(() {
                                    _longEdge = v;
                                    _done = null;
                                  }),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.aspect_ratio_rounded, size: 12, color: PcColors.faint),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Output: $outText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: PcColors.muted),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: PcColors.inset, borderRadius: BorderRadius.circular(4), border: Border.all(color: PcColors.borderSoft)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(Icons.offline_pin_outlined, size: 13, color: PcColors.green),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            gif
                                ? 'Every timeline frame is rendered offline with the same edit (crop, straighten, tone, curve, mixer, masks, vignette, grain) in playback order with its own duration. A copy is filed in My Photos.'
                                : 'Rendered offline with crop, straighten, noise reduction, sharpening, spot heal, the tone matrix, curve, colour mixer, local masks, vignette and grain baked in. EXIF is preserved; a copy is filed in My Photos.',
                            style: TextStyle(fontSize: 10.6, height: 1.45, color: PcColors.muted.withValues(alpha: 0.95)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.photo.isRaw && widget.photo.raw != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: PcColors.inset, borderRadius: BorderRadius.circular(4), border: Border.all(color: PcColors.borderSoft)),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(Icons.camera_outlined, size: 13, color: PcColors.accent),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '${widget.photo.raw!.label} — RAW files are developed from the camera\'s embedded preview.',
                              style: TextStyle(fontSize: 10.6, height: 1.45, color: PcColors.muted.withValues(alpha: 0.95)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 14, color: PcColors.red),
                          const SizedBox(width: 6),
                          Expanded(child: Text(_error!, style: const TextStyle(fontSize: 11.5, color: PcColors.red))),
                        ],
                      ),
                    ),
                  if (_done != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                        decoration: BoxDecoration(
                          color: PcColors.green.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: PcColors.green.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_outline_rounded, size: 16, color: PcColors.green),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Export complete', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: PcColors.green)),
                                  const SizedBox(height: 2),
                                  Text(_done!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: PcColors.textDim)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_busy)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        children: [
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: PcColors.accent)),
                          const SizedBox(width: 9),
                          Expanded(child: Text(_stage, style: const TextStyle(fontSize: 11.5, color: PcColors.textDim))),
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
                  if (_done != null) ...[
                    _DialogButton(
                      label: 'Export another',
                      primary: false,
                      onTap: () => setState(() => _done = null),
                    ),
                    const SizedBox(width: 8),
                    _DialogButton(label: 'Done', primary: true, icon: Icons.check_rounded, onTap: () => Navigator.of(context).pop(true)),
                  ] else ...[
                    _DialogButton(label: 'Cancel', primary: false, onTap: _busy ? null : () => Navigator.of(context).pop(false)),
                    const SizedBox(width: 8),
                    _DialogButton(
                      label: _busy ? 'Exporting…' : 'Export',
                      icon: Icons.save_alt_rounded,
                      primary: true,
                      onTap: _busy ? null : _export,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  final String label;
  final bool primary;
  final IconData? icon;
  final VoidCallback? onTap;
  const _DialogButton({required this.label, required this.primary, this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      builder: (context, hover) {
        final enabled = onTap != null;
        final Color bg;
        final Color fg;
        final Color border;
        if (primary) {
          bg = enabled ? (hover ? PcColors.accentHi : PcColors.accent) : PcColors.track;
          fg = enabled ? PcColors.accentInk : PcColors.muted;
          border = Colors.transparent;
        } else {
          bg = enabled && hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent;
          fg = enabled ? PcColors.textDim : PcColors.faint;
          border = PcColors.border;
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4), border: Border.all(color: border)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg, letterSpacing: 0.1)),
              ],
            ),
          ),
        );
      },
    );
  }
}
