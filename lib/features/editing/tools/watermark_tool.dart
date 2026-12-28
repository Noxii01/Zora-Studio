import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/services/export_service.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _FontOpt {
  final String name;
  final String? family;
  final FontStyle style;
  final double spacing;
  const _FontOpt(this.name, this.family, this.style, this.spacing);
}

const List<_FontOpt> _fonts = [
  _FontOpt('Sans', null, FontStyle.normal, 0.4),
  _FontOpt('Serif', 'serif', FontStyle.normal, 0.3),
  _FontOpt('Mono', 'monospace', FontStyle.normal, 0.8),
  _FontOpt('Italic', 'serif', FontStyle.italic, 0.2),
];

class _Ink {
  final String name;
  final Color color;
  const _Ink(this.name, this.color);
}

const List<_Ink> _inks = [
  _Ink('White', Colors.white),
  _Ink('Ink', Color(0xFF101318)),
  _Ink('Amber', AppColors.amber),
  _Ink('Cyan', AppColors.cyan),
  _Ink('Rose', AppColors.pink),
];

const List<String> _backdrops = ['No backdrop', 'Dark pill', 'Light pill'];
const List<String> _anchorNames = [
  'Top left',
  'Top center',
  'Top right',
  'Middle left',
  'Center',
  'Middle right',
  'Bottom left',
  'Bottom center',
  'Bottom right',
];

class WatermarkTool extends StatefulWidget {
  const WatermarkTool({super.key});
  @override
  State<WatermarkTool> createState() => _WatermarkToolState();
}

class _WatermarkToolState extends State<WatermarkTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _textCtl = TextEditingController(text: '© Your Name');
  final TextEditingController _tplCtl = TextEditingController(text: 'Signature');

  PhotoData _photo = SamplePhotos.primary;
  double _aspect = 4 / 3;
  int _loadToken = 0;

  bool _isLogo = false;
  Uint8List? _logoBytes;
  String _logoName = '';

  int _fontIdx = 0;
  int _inkIdx = 0;
  int _backdropIdx = 0;
  int _anchor = 8;
  double _size = 26;
  double _opacity = 90;
  double _margin = 20;
  bool _shadow = true;

  int _longEdge = 2560;
  bool _busy = false;
  List<Map<String, dynamic>> _saved = [];

  @override
  void initState() {
    super.initState();
    _saved = LocalStore.getJsonList(LocalStore.kSavedWatermarks);
    _loadPhoto(_photo);
  }

  @override
  void dispose() {
    _textCtl.dispose();
    _tplCtl.dispose();
    super.dispose();
  }

  Future<void> _loadPhoto(PhotoData p) async {
    final token = ++_loadToken;
    setState(() => _photo = p);
    try {
      final img = await decodeUiImage(p.bytes);
      final w = img.width, h = img.height;
      img.dispose();
      if (!mounted || token != _loadToken || w <= 0 || h <= 0) return;
      setState(() => _aspect = (w / h).clamp(0.5, 3.2).toDouble());
    } catch (_) {}
  }

  Alignment get _alignment {
    final col = _anchor % 3; // 0 left, 1 center, 2 right
    final row = _anchor ~/ 3; // 0 top, 1 middle, 2 bottom
    return Alignment((col - 1).toDouble(), (row - 1).toDouble());
  }

  Future<void> _pickLogo() async {
    final p = await pickSinglePhoto(saveToLibrary: false);
    if (p == null || !mounted) return;
    setState(() {
      _logoBytes = p.bytes;
      _logoName = p.name;
      _isLogo = true;
    });
    showToast(context, 'Logo added — transparent PNGs look best');
  }

  Future<void> _saveTemplate() async {
    final fallback = _isLogo ? (_logoName.isEmpty ? 'Logo overlay' : _logoName) : _textCtl.text.trim();
    final name = _tplCtl.text.trim().isEmpty ? (fallback.isEmpty ? 'Watermark' : fallback) : _tplCtl.text.trim();
    await LocalStore.addToList(LocalStore.kSavedWatermarks, {
      'name': name,
      'text': _textCtl.text.trim(),
      'style': _isLogo ? 'logo' : 'text',
      'font': _fonts[_fontIdx].name,
      'ink': _inks[_inkIdx].name,
      'backdrop': _backdropIdx,
      'anchor': _anchor,
      'size': _size,
      'opacity': _opacity,
      'margin': _margin,
      'shadow': _shadow,
    });
    _reloadSaved();
    if (!mounted) return;
    setState(() {});
    showToast(context, 'Template “$name” saved to Saved & Presets');
  }

  void _reloadSaved() {
    _saved = LocalStore.getJsonList(LocalStore.kSavedWatermarks);
  }

  void _applyTemplate(Map<String, dynamic> m) {
    setState(() {
      final text = (m['text'] ?? '').toString();
      if (text.isNotEmpty) _textCtl.text = text;
      final fontIdx = _fonts.indexWhere((f) => f.name == m['font']);
      if (fontIdx >= 0) _fontIdx = fontIdx;
      final inkIdx = _inks.indexWhere((i) => i.name == m['ink']);
      if (inkIdx >= 0) _inkIdx = inkIdx;
      if (m['backdrop'] is num) _backdropIdx = (m['backdrop'] as num).toInt().clamp(0, _backdrops.length - 1);
      if (m['anchor'] is num) _anchor = (m['anchor'] as num).toInt().clamp(0, 8);
      if (m['size'] is num) _size = (m['size'] as num).toDouble().clamp(12.0, 64.0);
      if (m['opacity'] is num) _opacity = (m['opacity'] as num).toDouble().clamp(15.0, 100.0);
      if (m['margin'] is num) _margin = (m['margin'] as num).toDouble().clamp(0.0, 48.0);
      if (m['shadow'] is bool) _shadow = m['shadow'] as bool;
      if (((m['style'] ?? 'text').toString() == 'logo') && _logoBytes != null) {
        _isLogo = true;
      } else {
        _isLogo = false;
      }
    });
    showToast(context, 'Applied “${(m['name'] ?? 'template').toString()}”');
  }

  Future<void> _exportBatch() async {
    if (_busy) return;
    if (SamplePhotos.samples.isEmpty) {
      showToast(context, 'No bundled samples available');
      return;
    }
    if (_isLogo && _logoBytes == null) {
      showToast(context, 'Pick a logo first');
      return;
    }
    final original = _photo;
    setState(() => _busy = true);
    var saved = 0;
    final total = SamplePhotos.samples.length;
    try {
      for (var i = 0; i < total; i++) {
        setState(() => _photo = SamplePhotos.samples[i]);
        await Future<void>.delayed(const Duration(milliseconds: 160));
        await WidgetsBinding.instance.endOfFrame;
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await WidgetsBinding.instance.endOfFrame;
        final bytes = await ExportService.capture(_captureKey, targetLongEdge: _longEdge);
        if (bytes == null) continue;
        await ExportService.saveBytes(
          bytes,
          filename: 'zora_watermarked_${(i + 1).toString().padLeft(2, '0')}.png',
          mime: 'image/png',
        );
        saved++;
      }
    } finally {
      if (mounted) {
        setState(() {
          _photo = original;
          _busy = false;
        });
      }
    }
    if (mounted) {
      showToast(context, saved == 0 ? 'Batch export failed' : '$saved photos watermarked · ${_longEdge}px');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      title: 'Watermark Studio',
      subtitle: 'Text or logo signatures · 9 anchors · batch export',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: AspectRatio(
              aspectRatio: _aspect,
              child: RepaintBoundary(
                key: _captureKey,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PhotoView(bytes: _photo.bytes),
                      Padding(
                        padding: EdgeInsets.all(_margin),
                        child: Align(
                          alignment: _alignment,
                          child: _watermark(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.place_outlined, size: 13, color: AppColors.muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text('Anchor: ${_anchorNames[_anchor]} · margin ${_margin.round()} px',
                    style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ),
              if (_busy) const TinyTag('EXPORTING…', color: AppColors.amber),
            ],
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _loadPhoto),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<bool>(
                  options: const [false, true],
                  selected: _isLogo,
                  labelOf: (v) => v ? 'Logo / Signature' : 'Text',
                  accent: AppColors.amber,
                  onSelected: (v) => setState(() => _isLogo = v),
                ),
                const SizedBox(height: 2),
                if (!_isLogo) ...[
                  AppField(
                    label: 'Watermark text',
                    hint: '© Your Name',
                    controller: _textCtl,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  const Padding(
                    padding: EdgeInsets.only(left: 2, bottom: 6),
                    child: Text('FONT STYLE',
                        style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  ),
                  SegPills<String>(
                    options: _fonts.map((f) => f.name).toList(),
                    selected: _fonts[_fontIdx].name,
                    accent: AppColors.violet,
                    onSelected: (name) {
                      final idx = _fonts.indexWhere((f) => f.name == name);
                      if (idx >= 0) setState(() => _fontIdx = idx);
                    },
                  ),
                  const SizedBox(height: 2),
                  const Padding(
                    padding: EdgeInsets.only(left: 2, bottom: 6),
                    child: Text('TEXT COLOUR',
                        style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (var i = 0; i < _inks.length; i++) _inkChip(i)],
                  ),
                ] else
                  _logoPicker(),
                const SizedBox(height: 6),
                ParamSlider(
                  label: _isLogo ? 'Logo size' : 'Text size',
                  value: _size,
                  min: 12,
                  max: 64,
                  divisions: 26,
                  valueText: '${_size.round()}px',
                  icon: Icons.format_size_rounded,
                  accent: AppColors.amber,
                  onReset: _size == 26 ? null : () => setState(() => _size = 26),
                  onChanged: (v) => setState(() => _size = v),
                ),
                ParamSlider(
                  label: 'Opacity',
                  value: _opacity,
                  min: 15,
                  max: 100,
                  divisions: 17,
                  valueText: '${_opacity.round()}%',
                  icon: Icons.opacity_rounded,
                  accent: AppColors.amber,
                  onReset: _opacity == 90 ? null : () => setState(() => _opacity = 90),
                  onChanged: (v) => setState(() => _opacity = v),
                ),
                ParamSlider(
                  label: 'Edge margin',
                  value: _margin,
                  min: 0,
                  max: 48,
                  divisions: 24,
                  valueText: '${_margin.round()}',
                  icon: Icons.border_outer_rounded,
                  accent: AppColors.cyan,
                  onReset: _margin == 20 ? null : () => setState(() => _margin = 20),
                  onChanged: (v) => setState(() => _margin = v),
                ),
                const SizedBox(height: 2),
                const Padding(
                  padding: EdgeInsets.only(left: 2, bottom: 6),
                  child: Text('BACKDROP',
                      style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                ),
                SegPills<int>(
                  options: const [0, 1, 2],
                  selected: _backdropIdx,
                  labelOf: (i) => _backdrops[i],
                  accent: AppColors.cyan,
                  onSelected: (i) => setState(() => _backdropIdx = i),
                ),
                if (!_isLogo)
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Soft drop shadow', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      Switch(
                        value: _shadow,
                        activeTrackColor: AppColors.amber,
                        onChanged: (v) => setState(() => _shadow = v),
                      ),
                    ],
                  ),
                const SizedBox(height: 4),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 2, bottom: 6),
                      child: Text('POSITION',
                          style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                    ),
                    _anchorGrid(),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 18),
                      Text(_anchorNames[_anchor], style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      const Text(
                        'Tap a cell to anchor the watermark. Pick a corner for a classic signature, or the centre for a gallery stamp.',
                        style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.amber, shape: BoxShape.circle)),
                          const SizedBox(width: 5),
                          const Expanded(
                            child: Text('Exported exactly where you see it',
                                style: TextStyle(fontSize: 10, color: AppColors.muted)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppField(
                  label: 'Template name',
                  hint: 'My Signature',
                  controller: _tplCtl,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                PrimaryButton(
                  label: 'Save template (${_saved.length} saved)',
                  icon: Icons.bookmark_add_outlined,
                  color: AppColors.violet,
                  onPressed: _saveTemplate,
                ),
                if (_saved.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('SAVED TEMPLATES · tap to apply',
                      style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in _saved.reversed.take(12))
                        GestureDetector(
                          onTap: () => _applyTemplate(m),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.violet.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.violet.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon((m['style'] ?? 'text') == 'logo' ? Icons.image_outlined : Icons.text_fields_rounded,
                                    size: 13, color: AppColors.violet),
                                const SizedBox(width: 6),
                                Text((m['name'] ?? 'Template').toString(),
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text('Delete templates any time in the Saved & Presets tab.',
                      style: TextStyle(fontSize: 10, color: AppColors.muted)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export',
            subtitle: 'Baked into the photo at 1080p, 2K or 4K',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExportBar(
                  captureKey: _captureKey,
                  baseName: 'zora_watermarked',
                  saveLabel: 'Export Watermarked Photo',
                  defaultLongEdge: 2560,
                  onLongEdgeChanged: (v) => _longEdge = v,
                ),
                const SizedBox(height: 10),
                GhostButton(
                  label: _busy ? 'Watermarking bundled samples…' : 'Apply to all bundled samples (batch)',
                  icon: Icons.burst_mode_outlined,
                  color: AppColors.cyan,
                  onPressed: _busy ? null : _exportBatch,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Batch applies this exact watermark to each of the 4 bundled sample photos and exports one PNG per photo at the selected resolution — handy for testing a template or preparing a consistent set.',
                  style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Watermark Studio overlays crisp text or your own logo directly onto the photo — no account, no branding from Zora, no upload. Save signatures you use often and reapply them in one tap.',
            color: AppColors.amber,
            icon: Icons.verified_user_outlined,
          ),
        ],
      ),
    );
  }

  Widget _inkChip(int i) {
    final sw = _inks[i];
    final sel = i == _inkIdx;
    return GestureDetector(
      onTap: () => setState(() => _inkIdx = i),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.12) : AppColors.cardAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: sw.color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24, width: 1.2),
              ),
            ),
            const SizedBox(width: 6),
            Text(sw.name,
                style: TextStyle(
                    fontSize: 11, fontWeight: sel ? FontWeight.w800 : FontWeight.w500, color: sel ? AppColors.amber : AppColors.text)),
          ],
        ),
      ),
    );
  }

  Widget _logoPicker() {
    final hasLogo = _logoBytes != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Row(
            children: [
              Container(
                width: 76,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFF0B0E12),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: hasLogo
                    ? Image.memory(_logoBytes!, fit: BoxFit.contain, gaplessPlayback: true)
                    : const Center(child: Icon(Icons.image_outlined, size: 20, color: AppColors.muted)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hasLogo ? (_logoName.isEmpty ? 'Custom logo' : _logoName) : 'No logo yet',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    const Text('PNG with transparency works best', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                    const SizedBox(height: 7),
                    GhostButton(
                      label: hasLogo ? 'Change logo' : 'Pick logo',
                      icon: Icons.add_photo_alternate_outlined,
                      small: true,
                      color: AppColors.cyan,
                      onPressed: _pickLogo,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Pick a signature, monogram or brand mark from your files. It is drawn over the photo with your chosen size, opacity, backdrop and anchor.',
          style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
        ),
      ],
    );
  }

  Widget _anchorGrid() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < 3; r++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (var c = 0; c < 3; c++) _anchorBtn(r * 3 + c)],
            ),
        ],
      ),
    );
  }

  Widget _anchorBtn(int i) {
    final sel = _anchor == i;
    return GestureDetector(
      onTap: () => setState(() => _anchor = i),
      child: Container(
        width: 30,
        height: 24,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.2) : AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border),
        ),
        child: Center(
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: sel ? AppColors.amber : AppColors.muted.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------- watermark
  Widget _watermark() {
    final opacity = (_opacity / 100).clamp(0.0, 1.0);
    final font = _fonts[_fontIdx];
    final ink = _inks[_inkIdx];

    Widget core;
    if (_isLogo) {
      if (_logoBytes == null) {
        core = Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
          ),
          child: const Text('Pick a logo to place it here',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white70)),
        );
      } else {
        core = Opacity(
          opacity: opacity,
          child: Image.memory(
            _logoBytes!,
            height: _size * 2.6,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
        );
      }
    } else {
      // Keep text legible against the chosen pill backdrop.
      var effective = ink.color;
      if (_backdropIdx == 2 && ink.name == 'White') effective = const Color(0xFF101318);
      if (_backdropIdx == 1 && ink.name == 'Ink') effective = Colors.white;
      final textColor = effective.withValues(alpha: opacity);
      final raw = _textCtl.text.trim().isEmpty ? '© Your Name' : _textCtl.text.trim();
      core = Text(
        raw,
        style: TextStyle(
          fontFamily: font.family,
          fontStyle: font.style,
          fontSize: _size,
          height: 1.12,
          fontWeight: FontWeight.w700,
          letterSpacing: font.spacing + _size * 0.025,
          color: textColor,
          shadows: _shadow && _backdropIdx == 0
              ? [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.58 * opacity),
                    blurRadius: _size * 0.24,
                    offset: Offset(0, _size * 0.055),
                  ),
                ]
              : null,
        ),
      );
    }

    if (_backdropIdx == 0) return core;
    final dark = _backdropIdx == 1;
    final pillColor = dark ? const Color(0xFF05070A) : const Color(0xFFF4F1EA);
    final isText = !_isLogo;
    return Container(
      padding: isText
          ? EdgeInsets.symmetric(horizontal: _size * 0.55, vertical: _size * 0.22)
          : EdgeInsets.all(_size * 0.3),
      decoration: BoxDecoration(
        color: pillColor.withValues(alpha: (dark ? 0.56 : 0.82) * opacity),
        borderRadius: BorderRadius.circular(isText ? _size * 0.9 : _size * 0.35),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.08 : 0.35), width: 0.8),
      ),
      child: core,
    );
  }
}
