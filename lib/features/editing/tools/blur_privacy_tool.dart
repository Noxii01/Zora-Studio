import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _Pixels {
  final int width;
  final int height;
  final Uint8List rgba;
  const _Pixels(this.width, this.height, this.rgba);
}

class _Swatch {
  final String name;
  final Color color;
  const _Swatch(this.name, this.color);
}

const List<_Swatch> _solidColors = [
  _Swatch('Black', Color(0xFF07090C)),
  _Swatch('Charcoal', Color(0xFF232A33)),
  _Swatch('Slate', Color(0xFF5B6675)),
  _Swatch('White', Color(0xFFF4F2ED)),
  _Swatch('Amber', Color(0xFFB8732A)),
  _Swatch('Skin', Color(0xFFC89476)),
];

const List<String> _modes = ['Blur', 'Mosaic', 'Solid', 'Frosted'];
const int _kMaxRegions = 6;

class _Region {
  double l, t, w, h; // normalized 0..1 inside the photo frame
  String mode;
  double strength; // 0..100
  int colorIdx;

  _Region({
    required this.l,
    required this.t,
    required this.w,
    required this.h,
    this.mode = 'Blur',
    this.strength = 55,
    this.colorIdx = 0,
  });
}

class BlurPrivacyTool extends StatefulWidget {
  const BlurPrivacyTool({super.key});
  @override
  State<BlurPrivacyTool> createState() => _BlurPrivacyToolState();
}

class _BlurPrivacyToolState extends State<BlurPrivacyTool> {
  final GlobalKey _captureKey = GlobalKey();

  PhotoData _photo = SamplePhotos.primary;
  double _aspect = 4 / 3;
  _Pixels? _pixels;
  int _loadToken = 0;
  List<_Region> _regions = [];
  int? _sel = 0;
  bool _dragResizing = false;

  @override
  void initState() {
    super.initState();
    _regions = [_defaultRegion()];
    _loadPhoto(_photo);
  }

  _Region _defaultRegion() => _Region(l: 0.34, t: 0.34, w: 0.32, h: 0.3, mode: 'Blur', strength: 55);

  Future<void> _loadPhoto(PhotoData p) async {
    final token = ++_loadToken;
    _photo = p;
    _aspect = 4 / 3;
    _pixels = null;
    _regions = [_defaultRegion()];
    _sel = 0;
    if (mounted) setState(() {});
    ui.Image? img;
    try {
      img = await decodeUiImage(p.bytes);
      if (token != _loadToken) {
        img.dispose();
        return;
      }
      final w = img.width, h = img.height;
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() {
        if (w > 0 && h > 0) _aspect = (w / h).clamp(0.5, 3.2).toDouble();
      });
      try {
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd != null && token == _loadToken && mounted) {
          final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
          setState(() => _pixels = _Pixels(w, h, bytes));
        }
      } catch (_) {
        // Mosaic falls back to blur when raw pixels are unavailable.
      }
    } catch (_) {
      // Keep the previous pixels/aspect untouched — the preview still works.
    } finally {
      img?.dispose();
    }
  }

  void _addRegion() {
    if (_regions.length >= _kMaxRegions) {
      showToast(context, 'Up to $_kMaxRegions privacy regions');
      return;
    }
    setState(() {
      final n = _regions.length;
      final r = _Region(
        l: (0.5 - 0.17 + (n % 2 == 0 ? -0.14 : 0.1)).clamp(0.02, 0.64),
        t: (0.5 - 0.15 + (n % 3 - 1) * 0.11).clamp(0.02, 0.68),
        w: 0.34,
        h: 0.26,
        mode: _sel != null && _sel! < _regions.length ? _regions[_sel!].mode : 'Blur',
        strength: 55,
        colorIdx: 0,
      );
      _regions.add(r);
      _sel = _regions.length - 1;
    });
  }

  void _removeSelected() {
    final s = _sel;
    if (s == null || s < 0 || s >= _regions.length) return;
    setState(() {
      _regions.removeAt(s);
      _sel = _regions.isEmpty ? null : math.min(s, _regions.length - 1);
    });
  }

  void _onDrag(int i, Offset delta, double w, double h) {
    if (i < 0 || i >= _regions.length) return;
    final r = _regions[i];
    setState(() {
      if (_dragResizing) {
        r.w = (r.w + delta.dx / w).clamp(0.06, 1.0 - r.l);
        r.h = (r.h + delta.dy / h).clamp(0.06, 1.0 - r.t);
      } else {
        r.l = (r.l + delta.dx / w).clamp(0.0, 1.0 - r.w);
        r.t = (r.t + delta.dy / h).clamp(0.0, 1.0 - r.h);
      }
    });
  }

  Color _typeColor(String mode) {
    switch (mode) {
      case 'Mosaic':
        return AppColors.cyan;
      case 'Solid':
        return AppColors.violet;
      case 'Frosted':
        return AppColors.blue;
      default:
        return AppColors.amber;
    }
  }

  IconData _modeIcon(String mode) {
    switch (mode) {
      case 'Mosaic':
        return Icons.grid_on_rounded;
      case 'Solid':
        return Icons.rectangle_rounded;
      case 'Frosted':
        return Icons.ac_unit_rounded;
      default:
        return Icons.blur_on_rounded;
    }
  }

  String _strengthLabel(String mode) {
    switch (mode) {
      case 'Mosaic':
        return 'Pixel block size';
      case 'Frosted':
        return 'Frost intensity';
      default:
        return 'Blur radius';
    }
  }

  String _strengthHint(String mode) {
    switch (mode) {
      case 'Mosaic':
        return 'Higher values make bigger pixel blocks — strongest redaction for faces, screens and number plates.';
      case 'Solid':
        return 'Solid fill completely hides everything underneath. Pick a colour close to its surroundings for a cleaner edit.';
      case 'Frosted':
        return 'Frosted glass blurs the area and lays a milky veil over it — a softer, editorial way to hide a face or sign.';
      default:
        return 'Blur smears detail until it cannot be read. Raise the radius for anything sensitive.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = _sel;
    final hasSel = sel != null && sel >= 0 && sel < _regions.length;
    final region = hasSel ? _regions[sel] : null;
    return ToolScaffold(
      title: 'Blur & Privacy',
      subtitle: 'Hide faces, screens & plates · blur, mosaic, solid or frosted',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: AspectRatio(
              aspectRatio: _aspect,
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth;
                final h = c.maxHeight.isFinite ? c.maxHeight : w / _aspect;
                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        key: _captureKey,
                        child: _photoLayer(w, h),
                      ),
                    ),
                    // Selection chrome + drag targets live above the capture
                    // boundary so they never leak into exported photos.
                    for (var i = 0; i < _regions.length; i++) _interactive(i, w, h),
                  ],
                );
              }),
            ),
          ),
          const SizedBox(height: 6),
          const Row(
            children: [
              Icon(Icons.touch_app_outlined, size: 13, color: AppColors.muted),
              SizedBox(width: 5),
              Expanded(
                child: Text('Drag a region to move it. Select it, then drag the amber corner to resize.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _loadPhoto),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: 'Add region',
                  icon: Icons.add_rounded,
                  small: true,
                  color: AppColors.cyan,
                  onPressed: _regions.length >= _kMaxRegions ? null : _addRegion,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Remove selected',
                  icon: Icons.delete_outline_rounded,
                  small: true,
                  color: AppColors.red,
                  onPressed: hasSel ? _removeSelected : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_regions.isNotEmpty)
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (var i = 0; i < _regions.length; i++) _regionChip(i),
              ],
            )
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('No regions yet. Tap “Add region”, then drag and resize it over anything private.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.4)),
            ),
          const SizedBox(height: 10),
          if (region != null) _editorCard(sel!, region),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export redacted photo',
            subtitle: 'Regions are baked into the PNG at your chosen resolution',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExportBar(
                  captureKey: _captureKey,
                  baseName: 'zora_privacy_edit',
                  saveLabel: 'Export Redacted Photo',
                ),
                const SizedBox(height: 6),
                Text(
                  _regions.isEmpty
                      ? 'No privacy regions are applied yet — add one so the export is properly redacted.'
                      : '${_regions.length} region${_regions.length == 1 ? '' : 's'} will be redacted. Selection outlines and resize handles are never exported.',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Blur & Privacy edits happen entirely on this device — the photo is never uploaded, so it is safe for ID documents, children’s faces, addresses or anything else you need to share carefully. Up to six regions per photo, each with its own redaction style and strength.',
            color: AppColors.violet,
            icon: Icons.shield_outlined,
          ),
        ],
      ),
    );
  }

  Widget _regionChip(int i) {
    final r = _regions[i];
    final selected = _sel == i;
    final tc = _typeColor(r.mode);
    return GestureDetector(
      onTap: () => setState(() => _sel = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? tc.withValues(alpha: 0.14) : AppColors.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? tc : AppColors.border, width: selected ? 1.4 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_modeIcon(r.mode), size: 13, color: selected ? tc : AppColors.muted),
            const SizedBox(width: 6),
            Text('Region ${i + 1} · ${r.mode}',
                style: TextStyle(
                    fontSize: 11.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w500, color: selected ? tc : AppColors.text)),
          ],
        ),
      ),
    );
  }

  Widget _editorCard(int sel, _Region region) {
    final tc = _typeColor(region.mode);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TinyTag('REGION ${sel + 1}', color: tc),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${region.mode} redaction',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              ),
              Text(
                '${(region.w * 100).round()}% × ${(region.h * 100).round()}%',
                style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegPills<String>(
            options: _modes,
            selected: region.mode,
            accent: tc,
            onSelected: (m) => setState(() => region.mode = m),
          ),
          if (region.mode == 'Solid') ...[
            const SizedBox(height: 2),
            const Text('FILL COLOUR',
                style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 7),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _solidColors.length; i++)
                  GestureDetector(
                    onTap: () => setState(() => region.colorIdx = i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: i == region.colorIdx ? AppColors.amber.withValues(alpha: 0.12) : AppColors.cardAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: i == region.colorIdx ? AppColors.amber : AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: _solidColors[i].color,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white24, width: 1.2),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(_solidColors[i].name,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: i == region.colorIdx ? FontWeight.w800 : FontWeight.w500,
                                  color: i == region.colorIdx ? AppColors.amber : AppColors.text)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ] else
            ParamSlider(
              label: _strengthLabel(region.mode),
              value: region.strength,
              min: 0,
              max: 100,
              divisions: 20,
              valueText: '${region.strength.round()}',
              icon: _modeIcon(region.mode),
              accent: AppColors.amber,
              onChanged: (v) => setState(() => region.strength = v),
            ),
          const SizedBox(height: 4),
          Text(_strengthHint(region.mode), style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4)),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- preview
  Widget _photoLayer(double w, double h) {
    return Stack(
      fit: StackFit.expand,
      children: [
        PhotoView(bytes: _photo.bytes),
        for (final r in _regions)
          Positioned(
            left: r.l * w,
            top: r.t * h,
            width: (r.w * w).clamp(2.0, w),
            height: (r.h * h).clamp(2.0, h),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: _regionContent(r, w, h),
            ),
          ),
      ],
    );
  }

  Widget _regionContent(_Region r, double w, double h) {
    switch (r.mode) {
      case 'Solid':
        final idx = r.colorIdx.clamp(0, _solidColors.length - 1);
        return ColoredBox(color: _solidColors[idx].color);
      case 'Mosaic':
        final px = _pixels;
        if (px == null) return _blurContent(r, w, h, 20);
        final regionW = r.w * w;
        final regionH = r.h * h;
        final cols = (26 - r.strength / 100 * 22).round().clamp(4, 26);
        final rows = (cols * regionH / math.max(1.0, regionW)).round().clamp(1, 48);
        return CustomPaint(
          painter: _MosaicPainter(
            pixels: px,
            region: Rect.fromLTWH(r.l * w, r.t * h, regionW, regionH),
            cols: cols,
            rows: rows,
            stackW: w,
            stackH: h,
          ),
        );
      case 'Frosted':
        final blur = _blurContent(r, w, h, 5 + r.strength * 0.22);
        return Stack(
          fit: StackFit.expand,
          children: [
            blur,
            ColoredBox(color: Colors.white.withValues(alpha: (0.16 + r.strength / 100 * 0.38).clamp(0.0, 0.6))),
          ],
        );
      default: // Blur
        return _blurContent(r, w, h, 4 + r.strength * 0.32);
    }
  }

  /// Blurs the real pixels underneath the region by painting a full-size copy
  /// of the blurred photo, offset so it lines up with the region window.
  Widget _blurContent(_Region r, double w, double h, double sigma) {
    return ClipRect(
      child: Transform.translate(
        offset: Offset(-(r.l * w), -(r.t * h)),
        child: SizedBox(
          width: w,
          height: h,
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: ui.TileMode.clamp),
            child: PhotoView(bytes: _photo.bytes),
          ),
        ),
      ),
    );
  }

  Widget _interactive(int i, double w, double h) {
    final r = _regions[i];
    final sel = _sel == i;
    return Positioned(
      left: r.l * w,
      top: r.t * h,
      width: (r.w * w).clamp(2.0, w),
      height: (r.h * h).clamp(2.0, h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _sel = i),
        onPanStart: (d) {
          final boxW = r.w * w, boxH = r.h * h;
          _dragResizing = sel && d.localPosition.dx >= boxW - 26 && d.localPosition.dy >= boxH - 26;
          if (_sel != i) setState(() => _sel = i);
        },
        onPanUpdate: (d) => _onDrag(i, d.delta, w, h),
        child: Stack(
          children: [
            if (sel)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white.withValues(alpha: 0.92), width: 1.4),
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 5)],
                    ),
                  ),
                ),
              ),
            if (sel)
              Positioned(
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    width: 21,
                    height: 21,
                    decoration: const BoxDecoration(
                      color: AppColors.amber,
                      borderRadius: BorderRadius.only(topLeft: Radius.circular(8), bottomRight: Radius.circular(3)),
                    ),
                    child: const Icon(Icons.open_in_full_rounded, size: 11, color: Color(0xFF0A0C10)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Draws flat averaged pixel blocks over the region — a true mosaic that
/// samples the real photo pixels (mapped through BoxFit.cover).
class _MosaicPainter extends CustomPainter {
  final _Pixels pixels;
  final Rect region; // stack coordinates
  final int cols;
  final int rows;
  final double stackW;
  final double stackH;

  const _MosaicPainter({
    required this.pixels,
    required this.region,
    required this.cols,
    required this.rows,
    required this.stackW,
    required this.stackH,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pw = pixels.width, ph = pixels.height;
    if (pw <= 0 || ph <= 0 || pixels.rgba.length < pw * ph * 4) return;
    final scale = math.max(stackW / pw, stackH / ph);
    final dispW = pw * scale, dispH = ph * scale;
    final ox = (stackW - dispW) / 2, oy = (stackH - dispH) / 2;
    final cw = region.width / cols, ch = region.height / rows;
    final paint = Paint()..style = PaintingStyle.fill;
    final data = pixels.rgba;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final dx = region.left + i * cw;
        final dy = region.top + j * ch;
        final ix0 = ((dx - ox) / scale).floor().clamp(0, pw - 1);
        final iy0 = ((dy - oy) / scale).floor().clamp(0, ph - 1);
        final ix1 = ((dx + cw - ox) / scale).ceil().clamp(1, pw);
        final iy1 = ((dy + ch - oy) / scale).ceil().clamp(1, ph);
        final stepX = math.max(1, ((ix1 - ix0) / 4).floor());
        final stepY = math.max(1, ((iy1 - iy0) / 4).floor());
        var r = 0, g = 0, b = 0, n = 0;
        for (var y = iy0; y < iy1; y += stepY) {
          final rowBase = y * pw * 4;
          for (var x = ix0; x < ix1; x += stepX) {
            final idx = rowBase + x * 4;
            if (idx + 2 < data.length) {
              r += data[idx];
              g += data[idx + 1];
              b += data[idx + 2];
              n++;
            }
          }
        }
        if (n == 0) continue;
        paint.color = Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
        // Painter coordinates are local to the region box.
        canvas.drawRect(Rect.fromLTWH(i * cw, j * ch, cw + 0.6, ch + 0.6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MosaicPainter old) =>
      old.pixels != pixels ||
      old.region != region ||
      old.cols != cols ||
      old.rows != rows ||
      old.stackW != stackW ||
      old.stackH != stackH;
}
