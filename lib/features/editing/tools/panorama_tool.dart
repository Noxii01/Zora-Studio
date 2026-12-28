import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../core/services/export_service.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class PanoramaTool extends StatefulWidget {
  const PanoramaTool({super.key});
  @override
  State<PanoramaTool> createState() => _PanoramaToolState();
}

class _PanoramaToolState extends State<PanoramaTool> with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late AnimationController _panAnim;

  List<PhotoData> _photos = [];
  double _overlap = 0.18; // fraction of each tile shared with the next
  double _feather = 70; // 0..100 softness of the blended seam
  bool _panning = true;
  bool _busy = false;
  int _longEdge = 3840;

  @override
  void initState() {
    super.initState();
    _fillSamples();
    _panAnim = AnimationController(vsync: this, duration: const Duration(seconds: 11))
      ..addListener(() {
        if (_scroll.hasClients && _panning) {
          final max = _scroll.position.maxScrollExtent;
          if (max > 0) _scroll.jumpTo(_panAnim.value * max);
        }
      });
    _panAnim.repeat(reverse: true);
  }

  @override
  void dispose() {
    _panAnim.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _fillSamples() {
    final s = SamplePhotos.samples;
    if (s.isEmpty) {
      _photos = [];
      return;
    }
    // Prefer visually distinct photos: Alpine, Golden Hour, Milky Way.
    final picks = <PhotoData>[];
    for (final name in ['Alpine', 'Golden', 'Milky']) {
      final p = SamplePhotos.byName(name);
      if (p.bytes.isNotEmpty && !picks.any((e) => e.name == p.name)) picks.add(p);
    }
    _photos = picks.length >= 2 ? picks : List<PhotoData>.from(s.take(3));
  }

  void _togglePan() {
    setState(() => _panning = !_panning);
    if (_panning) {
      _panAnim.repeat(reverse: true);
    } else {
      _panAnim.stop();
    }
  }

  Future<void> _addPicked() async {
    if (_photos.length >= 6) {
      showToast(context, 'Panorama supports up to 6 photos');
      return;
    }
    final p = await showPhotoLibraryPicker(context, title: 'Add photo to panorama', importLabel: 'Import from device');
    if (p != null && mounted) setState(() => _photos = [..._photos, p]);
  }

  Future<void> _export() async {
    if (_busy) return;
    if (_photos.length < 2) {
      showToast(context, 'Add at least 2 photos');
      return;
    }
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final bytes = await compute(_composePanorama, <String, dynamic>{
        'photos': [for (final p in _photos) p.bytes],
        'overlap': _overlap,
        'feather': _feather,
        'longEdge': _longEdge,
      });
      if (bytes == null) {
        if (mounted) showToast(context, 'Could not compose the panorama');
      } else {
        final msg = await ExportService.saveBytes(bytes, filename: 'zora_panorama_${_photos.length}shots.jpg', mime: 'image/jpeg');
        if (mounted) showToast(context, msg);
      }
    } catch (_) {
      if (mounted) showToast(context, 'Compose failed — try different photos');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _photos.length;
    return ToolScaffold(
      title: 'Panorama Builder',
      subtitle: 'Stitch 2–6 photos with feathered overlap & animated pan',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: LayoutBuilder(builder: (context, c) {
              final h = c.maxWidth * 0.56;
              final step = c.maxWidth * (1 - _overlap);
              final totalW = n == 0 ? c.maxWidth : step * (n - 1) + c.maxWidth;
              final featherFrac = (_overlap * (0.25 + _feather / 100 * 0.75)).clamp(0.01, 0.95).toDouble();
              return ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: h,
                  width: c.maxWidth,
                  child: n == 0
                      ? const ColoredBox(color: AppColors.cardAlt, child: Center(child: NoPhotoHint()))
                      : SingleChildScrollView(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          physics: _panning ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                          child: SizedBox(
                            width: totalW,
                            height: h,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                for (var i = 0; i < n; i++)
                                  Positioned(
                                    left: i * step,
                                    top: 0,
                                    width: c.maxWidth,
                                    height: h,
                                    child: i == 0
                                        ? PhotoView(bytes: _photos[i].bytes)
                                        : ShaderMask(
                                            blendMode: BlendMode.dstIn,
                                            shaderCallback: (rect) => LinearGradient(
                                              begin: Alignment.centerLeft,
                                              end: Alignment.centerRight,
                                              colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
                                              stops: [0.0, featherFrac.clamp(0.01, 0.95), 1.0],
                                            ).createShader(rect),
                                            child: PhotoView(bytes: _photos[i].bytes),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: _panning ? 'Pause pan' : 'Animated pan',
                  icon: _panning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  small: true,
                  color: _panning ? AppColors.cyan : AppColors.text,
                  onPressed: n < 2 ? null : _togglePan,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Pick Photo',
                  icon: Icons.add_photo_alternate_outlined,
                  small: true,
                  onPressed: _addPicked,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Reset samples',
                  icon: Icons.auto_awesome_rounded,
                  small: true,
                  color: AppColors.amber,
                  onPressed: () => setState(_fillSamples),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SHOTS IN PANORAMA · $n / 6  (tap × to remove, drag the preview when paused)',
                    style: const TextStyle(fontSize: 10, letterSpacing: 0.6, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (n == 0)
                  const Text('Add photos with Pick Photo.', style: TextStyle(fontSize: 12, color: AppColors.muted))
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < n; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 78,
                                    height: 58,
                                    child: PhotoView(bytes: _photos[i].bytes),
                                  ),
                                ),
                                Positioned(
                                  left: 4,
                                  bottom: 3,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(color: const Color(0xB305070A), borderRadius: BorderRadius.circular(5)),
                                    child: Text('${i + 1}', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800)),
                                  ),
                                ),
                                Positioned(
                                  right: -6,
                                  top: -6,
                                  child: GestureDetector(
                                    onTap: n <= 2 ? null : () => setState(() => _photos = [..._photos]..removeAt(i)),
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: n <= 2 ? AppColors.cardAlt : AppColors.red,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppColors.bg, width: 2),
                                      ),
                                      child: Icon(Icons.close_rounded, size: 11, color: n <= 2 ? AppColors.muted : Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(
              children: [
                ParamSlider(
                  label: 'Seam overlap',
                  value: _overlap * 100,
                  min: 4,
                  max: 42,
                  divisions: 19,
                  valueText: '${(_overlap * 100).round()}%',
                  icon: Icons.layers_outlined,
                  accent: AppColors.amber,
                  onChanged: (v) => setState(() => _overlap = v / 100),
                ),
                ParamSlider(
                  label: 'Feather softness',
                  value: _feather,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  valueText: '${_feather.round()}%',
                  icon: Icons.blur_on_rounded,
                  accent: AppColors.amber,
                  onChanged: (v) => setState(() => _feather = v),
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Each shot keeps its own aspect ratio at a shared height. In the overlap band pixels are blended with a soft alpha ramp so seams disappear. For best results shoot with ~20–30% overlap and similar exposure.',
                    style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('EXPORT WIDTH',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegPills<int>(
                  options: const [1920, 2560, 3840],
                  selected: _longEdge,
                  labelOf: (v) => v == 3840 ? '4K Ultra' : (v == 2560 ? '2K' : '1080p+'),
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _longEdge = v),
                ),
                const SizedBox(height: 6),
                PrimaryButton(
                  label: _busy ? 'Composing ${_photos.length} photos…' : 'Compose & Export Panorama (JPG)',
                  icon: _busy ? Icons.hourglass_top_rounded : Icons.download_rounded,
                  color: AppColors.green,
                  onPressed: _busy || n < 2 ? null : _export,
                ),
                const SizedBox(height: 6),
                const Text('Rendered pixel-by-pixel on your device with feathered blending — no server, no stitching artefacts from cloud compression.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Tip: turn on “Animated pan” to preview how the finished panorama will scroll. Pause it to drag the preview by hand.',
            color: AppColors.amber,
            icon: Icons.swipe_rounded,
          ),
        ],
      ),
    );
  }
}

/// Pure-Dart panorama compositor. Runs in a background isolate on native.
Uint8List? _composePanorama(Map<String, dynamic> args) {
  try {
    final raw = args['photos'] as List;
    final overlap = (args['overlap'] as num).toDouble();
    final feather = (args['feather'] as num).toDouble();
    final longEdge = (args['longEdge'] as int).toInt();
    final decoded = <img.Image>[];
    for (final b in raw) {
      final im = img.decodeImage(b as Uint8List);
      if (im != null && im.width > 0 && im.height > 0) decoded.add(im);
    }
    if (decoded.length < 2) return null;

    // Tile widths at a nominal height of 1.
    final ratios = [for (final im in decoded) im.width / im.height];
    double total = 0;
    for (var i = 0; i < ratios.length; i++) {
      total += ratios[i];
      if (i < ratios.length - 1) total -= overlap * ratios[i];
    }
    final h = (longEdge / total).clamp(240.0, 2400.0).floor();
    final widths = [for (final r in ratios) (r * h).round().clamp(1, longEdge * 2)];
    final starts = <int>[];
    var cur = 0;
    for (var i = 0; i < widths.length; i++) {
      starts.add(cur);
      cur += widths[i] - (overlap * widths[i]).round() * (i < widths.length - 1 ? 1 : 0);
    }
    final canvasW = starts.last + widths.last;
    final canvas = img.Image(width: canvasW, height: h, numChannels: 3);

    for (var i = 0; i < decoded.length; i++) {
      final tw = widths[i];
      final tile = img.copyResize(decoded[i], width: tw, height: h, interpolation: img.Interpolation.average);
      final ov = i == 0 ? 0 : (overlap * tw).round();
      final startX = starts[i];
      final soft = (feather / 100).clamp(0.05, 1.0);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < tw; x++) {
          final dx = startX + x;
          if (dx < 0 || dx >= canvasW) continue;
          final src = tile.getPixel(x, y);
          double w = 1;
          if (ov > 0 && x < ov) {
            final t = (x / ov).clamp(0.0, 1.0);
            final smooth = t * t * (3 - 2 * t);
            // Higher feather => wider transition across the overlap band.
            w = t < (1 - soft) ? 0.0 : ((t - (1 - soft)) / soft).clamp(0.0, 1.0);
            w = w * w * (3 - 2 * w);
            w = smooth * 0.5 + w * 0.5;
          }
          if (w >= 0.999) {
            canvas.setPixelRgb(dx, y, src.r, src.g, src.b);
          } else if (w > 0.001) {
            final dst = canvas.getPixel(dx, y);
            canvas.setPixelRgb(
              dx,
              y,
              (dst.r * (1 - w) + src.r * w).round(),
              (dst.g * (1 - w) + src.g * w).round(),
              (dst.b * (1 - w) + src.b * w).round(),
            );
          }
        }
      }
    }
    return img.encodeJpg(canvas, quality: 92);
  } catch (_) {
    return null;
  }
}
