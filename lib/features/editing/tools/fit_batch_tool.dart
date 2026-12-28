import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../core/services/export_service.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _Format {
  final String name;
  final String slug;
  final int w, h;
  const _Format(this.name, this.slug, this.w, this.h);
}

const List<_Format> _formats = [
  _Format('IG Square', 'ig_square', 1080, 1080),
  _Format('IG Portrait 4:5', 'ig_portrait', 1080, 1350),
  _Format('IG Story / Reel', 'ig_story', 1080, 1920),
  _Format('IG Landscape', 'ig_landscape', 1080, 566),
  _Format('YouTube 1080p', 'yt_1080', 1920, 1080),
  _Format('YouTube 4K', 'yt_4k', 3840, 2160),
  _Format('X / Twitter', 'x_post', 1600, 900),
  _Format('Pinterest Pin', 'pinterest', 1000, 1500),
  _Format('Print 4×6 in', 'print_4x6', 1800, 1200),
  _Format('Print 5×7 in', 'print_5x7', 2100, 1500),
  _Format('Wallpaper 2K', 'wallpaper_2k', 2560, 1440),
  _Format('Avatar', 'avatar', 800, 800),
  _Format('LinkedIn Banner', 'linkedin', 1584, 396),
];

class _BgColor {
  final String name;
  final int r, g, b;
  const _BgColor(this.name, this.r, this.g, this.b);
  Color get color => Color.fromARGB(255, r, g, b);
}

const List<_BgColor> _bgs = [
  _BgColor('Ink', 11, 13, 17),
  _BgColor('White', 247, 245, 240),
  _BgColor('Charcoal', 31, 35, 43),
  _BgColor('Cream', 241, 231, 214),
  _BgColor('Amber', 184, 115, 42),
];

class FitBatchTool extends StatefulWidget {
  const FitBatchTool({super.key});
  @override
  State<FitBatchTool> createState() => _FitBatchToolState();
}

class _FitBatchToolState extends State<FitBatchTool> {
  List<PhotoData> _photos = [];
  int _cur = 0;
  int _fmtIdx = 0;
  bool _cover = true;
  int _bgIdx = 0;
  bool _busy = false;
  List<Uint8List> _results = [];
  List<String> _resultNames = [];

  _Format get _fmt => _formats[_fmtIdx];

  @override
  void initState() {
    super.initState();
    _resetSamples();
  }

  void _resetSamples() {
    final s = SamplePhotos.samples;
    _photos = s.isEmpty ? [] : [for (var i = 0; i < math.min(3, s.length); i++) s[i]];
    _cur = 0;
    _results = [];
    _resultNames = [];
  }

  Future<void> _pickPhotos() async {
    final picked = await pickMultiplePhotos(limit: 12);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _photos = [..._photos, ...picked].take(16).toList();
      _cur = _photos.length - 1;
      _results = [];
      _resultNames = [];
    });
  }

  Future<void> _process() async {
    if (_busy) return;
    if (_photos.isEmpty) {
      showToast(context, 'Add at least one photo');
      return;
    }
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final bg = _bgs[_bgIdx];
      final out = await compute(_processFitBatch, <String, dynamic>{
        'photos': [for (final p in _photos) p.bytes],
        'w': _fmt.w,
        'h': _fmt.h,
        'cover': _cover,
        'rgb': [bg.r, bg.g, bg.b],
        'quality': 90,
      });
      var saved = 0;
      final names = <String>[];
      for (var i = 0; i < out.length; i++) {
        final name = 'zora_${_fmt.slug}_${(i + 1).toString().padLeft(2, '0')}.jpg';
        await ExportService.saveEncoded(out[i], filename: name, mime: 'image/jpeg');
        names.add(name);
        saved++;
      }
      if (!mounted) return;
      setState(() {
        _results = out;
        _resultNames = names;
      });
      showToast(context, saved == 0 ? 'Could not process these photos' : '$saved photos exported · ${_fmt.w}×${_fmt.h}');
    } catch (_) {
      if (mounted) showToast(context, 'Processing failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewBytes = _photos.isEmpty ? null : _photos[_cur.clamp(0, _photos.length - 1)].bytes;
    final aspect = _fmt.w / _fmt.h;
    final bg = _bgs[_bgIdx];
    return ToolScaffold(
      title: 'Fit & Resize Batch',
      subtitle: 'Batch-fit photos to 13 platform sizes · cover or padded contain',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ------------------------------------------------ preview
          PreviewFrame(
            child: SizedBox(
              height: 230,
              width: double.infinity,
              child: Center(
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: previewBytes == null
                        ? Container(color: bg.color, child: const Center(child: NoPhotoHint()))
                        : _cover
                            ? PhotoView(bytes: previewBytes, fit: BoxFit.cover)
                            : ColoredBox(
                                color: bg.color,
                                child: PhotoView(bytes: previewBytes, fit: BoxFit.contain),
                              ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TinyTag('${_fmt.w} × ${_fmt.h} PX', color: AppColors.cyan),
              TinyTag(_cover ? 'COVER · CROPS EDGES' : 'CONTAIN · PADDED', color: AppColors.amber),
              if (_photos.isNotEmpty)
                Text('Preview: ${_photos[_cur.clamp(0, _photos.length - 1)].name}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
            ],
          ),
          const SizedBox(height: 8),

          // ------------------------------------------------ photos
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PHOTOS IN BATCH · ${_photos.length}  (tap to preview)',
                    style: const TextStyle(fontSize: 10, letterSpacing: 0.6, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 62,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < _photos.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => setState(() => _cur = i),
                            child: Container(
                              width: 78,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: i == _cur ? AppColors.amber : AppColors.border, width: i == _cur ? 2 : 1),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: PhotoView(bytes: _photos[i].bytes),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: GhostButton(
                        label: 'Pick Photos',
                        icon: Icons.add_photo_alternate_outlined,
                        small: true,
                        color: AppColors.cyan,
                        onPressed: _pickPhotos,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'Reset samples',
                        icon: Icons.auto_awesome_rounded,
                        small: true,
                        color: AppColors.amber,
                        onPressed: () => setState(_resetSamples),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ------------------------------------------------ format
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('TARGET PLATFORM SIZE',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _formats.length; i++)
                      GestureDetector(
                        onTap: () => setState(() {
                          _fmtIdx = i;
                          _results = [];
                          _resultNames = [];
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 130),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: i == _fmtIdx ? AppColors.amber.withValues(alpha: 0.14) : AppColors.cardAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: i == _fmtIdx ? AppColors.amber : AppColors.border, width: i == _fmtIdx ? 1.4 : 1),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_formats[i].name,
                                  style: TextStyle(
                                      fontSize: 11.5, fontWeight: i == _fmtIdx ? FontWeight.w800 : FontWeight.w600, color: i == _fmtIdx ? AppColors.amber : AppColors.text)),
                              const SizedBox(height: 1),
                              Text('${_formats[i].w}×${_formats[i].h}',
                                  style: const TextStyle(fontSize: 9.5, color: AppColors.muted, letterSpacing: 0.2)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('FIT MODE', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                SegPills<bool>(
                  options: const [true, false],
                  selected: _cover,
                  labelOf: (v) => v ? 'Cover · crop to fill' : 'Contain · pad to fit',
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() {
                    _cover = v;
                    _results = [];
                    _resultNames = [];
                  }),
                ),
                if (!_cover) ...[
                  const SizedBox(height: 4),
                  const Text('PADDING COLOUR', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _bgs.length; i++)
                        GestureDetector(
                          onTap: () => setState(() => _bgIdx = i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: i == _bgIdx ? AppColors.amber.withValues(alpha: 0.12) : AppColors.cardAlt,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: i == _bgIdx ? AppColors.amber : AppColors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 13,
                                  height: 13,
                                  decoration: BoxDecoration(color: _bgs[i].color, shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
                                ),
                                const SizedBox(width: 6),
                                Text(_bgs[i].name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ------------------------------------------------ action
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PrimaryButton(
                  label: _busy ? 'Resizing & exporting ${_photos.length} photos…' : 'Resize & Export All ${_photos.length} Photos',
                  icon: _busy ? Icons.hourglass_top_rounded : Icons.download_rounded,
                  color: AppColors.green,
                  onPressed: _busy || _photos.isEmpty ? null : _process,
                ),
                const SizedBox(height: 6),
                Text(
                  _cover
                      ? 'Each photo is centre-cropped to ${_fmt.w}×${_fmt.h} (${_fmt.name}) with a high-quality resampler and saved as a separate JPG.'
                      : 'Each photo is scaled to fit inside ${_fmt.w}×${_fmt.h} and centred on a ${_bgs[_bgIdx].name.toLowerCase()} canvas, so nothing is cropped.',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 10),
            SectionCard(
              title: 'Ready · ${_results.length} files',
              subtitle: 'Saved to Photos on phones, downloaded on the web',
              icon: Icons.check_circle_outline_rounded,
              accent: AppColors.green,
              child: SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _results.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(_results[i], height: 64, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                      const SizedBox(height: 3),
                      Text(_resultNames[i].replaceFirst('zora_', ''), style: const TextStyle(fontSize: 8.5, color: AppColors.muted)),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          const InfoBanner(
            'Batch conversion runs in the background on your phone and in the browser on the web — no upload, no queue, no watermark. Mix photos from your gallery with the bundled samples and export them all to one consistent size set.',
            color: AppColors.amber,
            icon: Icons.collections_rounded,
          ),
        ],
      ),
    );
  }
}

/// Pure-Dart batch resizer. Returns JPEG bytes in the same order as input.
List<Uint8List> _processFitBatch(Map<String, dynamic> args) {
  final out = <Uint8List>[];
  try {
    final photos = args['photos'] as List;
    final tw = args['w'] as int;
    final th = args['h'] as int;
    final cover = args['cover'] as bool;
    final rgb = args['rgb'] as List;
    final quality = args['quality'] as int;
    final aspect = tw / th;
    for (final raw in photos) {
      final im = img.decodeImage(raw as Uint8List);
      if (im == null) continue;
      if (cover) {
        final srcAspect = im.width / im.height;
        int cw, ch, x0, y0;
        if (srcAspect > aspect) {
          ch = im.height;
          cw = (im.height * aspect).round().clamp(1, im.width);
          x0 = (im.width - cw) ~/ 2;
          y0 = 0;
        } else {
          cw = im.width;
          ch = (im.width / aspect).round().clamp(1, im.height);
          x0 = 0;
          y0 = (im.height - ch) ~/ 2;
        }
        final cropped = (cw == im.width && ch == im.height) ? im : img.copyCrop(im, x: x0, y: y0, width: cw, height: ch);
        final resized = img.copyResize(cropped, width: tw, height: th, interpolation: img.Interpolation.cubic);
        out.add(img.encodeJpg(resized, quality: quality));
      } else {
        final scale = math.min(tw / im.width, th / im.height);
        final rw = (im.width * scale).round().clamp(1, tw);
        final rh = (im.height * scale).round().clamp(1, th);
        final resized = img.copyResize(im, width: rw, height: rh, interpolation: img.Interpolation.cubic);
        final canvas = img.Image(width: tw, height: th, numChannels: 3);
        img.fill(canvas, color: img.ColorRgb8((rgb[0] as num).toInt(), (rgb[1] as num).toInt(), (rgb[2] as num).toInt()));
        img.compositeImage(canvas, resized, dstX: (tw - rw) ~/ 2, dstY: (th - rh) ~/ 2);
        out.add(img.encodeJpg(canvas, quality: quality));
      }
    }
  } catch (_) {
    // Return whatever was completed.
  }
  return out;
}
