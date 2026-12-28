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

class GridSplitTool extends StatefulWidget {
  const GridSplitTool({super.key});
  @override
  State<GridSplitTool> createState() => _GridSplitToolState();
}

class _GridSplitToolState extends State<GridSplitTool> {
  PhotoData _photo = SamplePhotos.primary;
  int _rows = 1;
  bool _is45 = false; // false = 1:1 tiles, true = 4:5 tiles
  bool _badges = true;
  int _startNum = 1;
  int _tileW = 1440;
  bool _busy = false;

  static const int _cols = 3;

  double get _tileRatio => _is45 ? 0.8 : 1.0;
  double get _gridAspect => _cols * _tileRatio / _rows;
  int get _count => _cols * _rows;
  int get _tileH => _is45 ? (_tileW * 1.25).round() : _tileW;
  String get _tileLabel => _is45 ? '$_tileW×$_tileH' : '$_tileW×$_tileW';

  Future<void> _exportTiles() async {
    if (_busy) return;
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final tiles = await compute(_splitGrid, <String, dynamic>{
        'bytes': _photo.bytes,
        'cols': _cols,
        'rows': _rows,
        'tileW': _tileW,
        'tileH': _tileH,
        'badge': _badges,
        'start': _startNum,
      });
      if (tiles.isEmpty) {
        if (mounted) showToast(context, 'Could not split this photo');
        return;
      }
      var saved = 0;
      for (var i = 0; i < tiles.length; i++) {
        await ExportService.saveBytes(tiles[i], filename: 'zora_grid_${_cols}x${_rows}_${(i + 1).toString().padLeft(2, '0')}.jpg', mime: 'image/jpeg');
        saved++;
      }
      if (mounted) showToast(context, '$saved tiles exported · $_tileLabel px each');
    } catch (_) {
      if (mounted) showToast(context, 'Export failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      title: 'Grid Splitter',
      subtitle: '3×1 to 3×4 tile sets · 1:1 or 4:5 · numbered badges',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: LayoutBuilder(builder: (context, c) {
              return Stack(
                children: [
                  RepaintBoundary(
                    key: _captureKey,
                    child: AspectRatio(
                      aspectRatio: _gridAspect,
                      child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _CutOverlayPainter(cols: _cols, rows: _rows, badges: _badges, start: _startNum)),
                    ),
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 6),
          const Text('Dashed overlay shows where the photo will be cut — overlay guides are not exported.',
              style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: (p) => setState(() => _photo = p)),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Grid · 3 columns × rows'),
                SegPills<int>(
                  options: const [1, 2, 3, 4],
                  selected: _rows,
                  labelOf: (r) => '3 × $r',
                  accent: AppColors.amber,
                  onSelected: (r) => setState(() => _rows = r),
                ),
                const SizedBox(height: 6),
                _label('Tile aspect ratio'),
                SegPills<bool>(
                  options: const [false, true],
                  selected: _is45,
                  labelOf: (v) => v ? '4:5 portrait' : '1:1 square',
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _is45 = v),
                ),
                const SizedBox(height: 6),
                _label('Tile resolution'),
                SegPills<int>(
                  options: const [1080, 1440, 2160],
                  selected: _tileW,
                  labelOf: (v) => v == 1080 ? '1080p' : (v == 1440 ? '2K' : '4K'),
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _tileW = v),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Numbered badges', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          SizedBox(height: 2),
                          Text('Draws 1, 2, 3… on each tile in reading order', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    Switch(
                      value: _badges,
                      activeTrackColor: AppColors.amber,
                      onChanged: (v) => setState(() => _badges = v),
                    ),
                  ],
                ),
                if (_badges)
                  ParamSlider(
                    label: 'First number',
                    value: _startNum.toDouble(),
                    min: 1,
                    max: 20,
                    divisions: 19,
                    valueText: '$_startNum',
                    icon: Icons.tag_rounded,
                    accent: AppColors.amber,
                    onChanged: (v) => setState(() => _startNum = v.round()),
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
                Row(
                  children: [
                    const Expanded(
                      child: Text('TILE SET', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                    ),
                    TinyTag('$_count TILES · $_tileLabel EACH', color: AppColors.cyan),
                  ],
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: _busy ? 'Rendering $_count tiles…' : 'Export $_count Tiles (JPG)',
                  icon: _busy ? Icons.hourglass_top_rounded : Icons.download_rounded,
                  color: AppColors.green,
                  onPressed: _busy ? null : _exportTiles,
                ),
                const SizedBox(height: 6),
                Text(
                  'Each tile is centre-cropped from the photo at full $_tileLabel resolution and saved as a separate high-quality JPG. Upload them in order to build one seamless grid post.',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Perfect for Instagram grid posts: a 3×1 strip shows one wide photo, 3×2 makes a six-tile mosaic, and 3×4 fills the first screen of your profile. Every tile is free and watermark-free.',
            color: AppColors.amber,
            icon: Icons.grid_on_rounded,
          ),
        ],
      ),
    );
  }

  final GlobalKey _captureKey = GlobalKey();

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(t, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
      );
}

class _CutOverlayPainter extends CustomPainter {
  final int cols, rows, start;
  final bool badges;
  const _CutOverlayPainter({required this.cols, required this.rows, required this.badges, required this.start});

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / cols, ch = size.height / rows;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..strokeWidth = 3.2;
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.95)
      ..strokeWidth = 1.5;
    for (var c = 1; c < cols; c++) {
      final x = cw * c;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), shadow);
      _dashed(canvas, Offset(x, 0), Offset(x, size.height), line);
    }
    for (var r = 1; r < rows; r++) {
      final y = ch * r;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), shadow);
      _dashed(canvas, Offset(0, y), Offset(size.width, y), line);
    }
    if (badges) {
      final rad = (math.min(cw, ch) * 0.085).clamp(9.0, 20.0);
      final fs = (rad * 1.25).clamp(10.0, 22.0);
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final center = Offset(c * cw + rad * 2.1, (r + 1) * ch - rad * 2.1);
          canvas.drawCircle(center, rad, Paint()..color = const Color(0xA60A0C10));
          canvas.drawCircle(
            center,
            rad,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = Colors.white.withValues(alpha: 0.85),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: '${start + r * cols + c}',
              style: TextStyle(fontSize: fs, fontWeight: FontWeight.w800, color: Colors.white, height: 1.0),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
        }
      }
    }
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 7.0, gap = 5.0;
    final total = (b - a).distance;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final e = math.min(d + dash, total);
      canvas.drawLine(a + dir * d, a + dir * e, paint);
      d = e + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _CutOverlayPainter old) =>
      old.cols != cols || old.rows != rows || old.badges != badges || old.start != start;
}

/// Pure-Dart grid splitter. Returns JPEG bytes for each tile in reading order.
List<Uint8List> _splitGrid(Map<String, dynamic> args) {
  try {
    final bytes = args['bytes'] as Uint8List;
    final cols = args['cols'] as int;
    final rows = args['rows'] as int;
    final tileW = args['tileW'] as int;
    final tileH = args['tileH'] as int;
    final badge = args['badge'] as bool;
    final start = args['start'] as int;
    final im = img.decodeImage(bytes);
    if (im == null) return const [];

    final gridW = cols * tileW, gridH = rows * tileH;
    final gridAspect = gridW / gridH;
    final srcAspect = im.width / im.height;
    int cropW, cropH, x0, y0;
    if (srcAspect > gridAspect) {
      cropH = im.height;
      cropW = (im.height * gridAspect).round().clamp(1, im.width);
      x0 = (im.width - cropW) ~/ 2;
      y0 = 0;
    } else {
      cropW = im.width;
      cropH = (im.width / gridAspect).round().clamp(1, im.height);
      x0 = 0;
      y0 = (im.height - cropH) ~/ 2;
    }
    final cropped = img.copyCrop(im, x: x0, y: y0, width: cropW, height: cropH);
    final grid = img.copyResize(cropped, width: gridW, height: gridH, interpolation: img.Interpolation.cubic);

    final out = <Uint8List>[];
    final br = (tileW * 0.034).round().clamp(20, 80);
    final font = tileW >= 1200 ? img.arial48 : img.arial24;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final tile = img.copyCrop(grid, x: c * tileW, y: r * tileH, width: tileW, height: tileH);
        if (badge) {
          final num = '${start + r * cols + c}';
          final bx = br * 2 + 4;
          final by = tileH - br * 2 - 4;
          img.fillCircle(tile, x: bx, y: by, radius: br, color: img.ColorRgba8(10, 12, 16, 160));
          img.drawCircle(tile, x: bx, y: by, radius: br, color: img.ColorRgba8(255, 255, 255, 220));
          var tw = 0.0;
          for (final code in num.codeUnits) {
            tw += font.characters[code]?.xAdvance ?? font.size * 0.55;
          }
          final tx = (bx - tw / 2).round();
          final ty = (by - font.lineHeight * 0.5).round();
          img.drawString(tile, num, font: font, x: tx, y: ty, color: img.ColorRgb8(255, 255, 255));
        }
        out.add(img.encodeJpg(tile, quality: 92));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
