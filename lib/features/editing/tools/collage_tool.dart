import 'package:flutter/material.dart';

import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _Layout {
  final String name;
  final List<Rect> rects;
  const _Layout(this.name, this.rects);
  int get count => rects.length;
}

List<Rect> _cols(int n) => [for (var i = 0; i < n; i++) Rect.fromLTWH(i / n, 0, 1 / n, 1)];
List<Rect> _rows(int n) => [for (var i = 0; i < n; i++) Rect.fromLTWH(0, i / n, 1, 1 / n)];
List<Rect> _grid(int c, int r) => [
      for (var row = 0; row < r; row++)
        for (var col = 0; col < c; col++) Rect.fromLTWH(col / c, row / r, 1 / c, 1 / r),
    ];

final List<_Layout> _layouts = [
  _Layout('Classic 2', const [Rect.fromLTWH(0, 0, .5, 1), Rect.fromLTWH(.5, 0, .5, 1)]),
  _Layout('Stacked 2', const [Rect.fromLTWH(0, 0, 1, .5), Rect.fromLTWH(0, .5, 1, .5)]),
  _Layout('Golden 2', const [Rect.fromLTWH(0, 0, .62, 1), Rect.fromLTWH(.62, 0, .38, 1)]),
  _Layout('Hero Left', const [Rect.fromLTWH(0, 0, .62, 1), Rect.fromLTWH(.62, 0, .38, .5), Rect.fromLTWH(.62, .5, .38, .5)]),
  _Layout('Hero Right', const [Rect.fromLTWH(.38, 0, .62, 1), Rect.fromLTWH(0, 0, .38, .5), Rect.fromLTWH(0, .5, .38, .5)]),
  _Layout('Hero Top', const [Rect.fromLTWH(0, 0, 1, .6), Rect.fromLTWH(0, .6, .5, .4), Rect.fromLTWH(.5, .6, .5, .4)]),
  _Layout('Hero Bottom', const [Rect.fromLTWH(0, 0, .5, .4), Rect.fromLTWH(.5, 0, .5, .4), Rect.fromLTWH(0, .4, 1, .6)]),
  _Layout('Trio', _cols(3)),
  _Layout('Triple Stack', _rows(3)),
  _Layout('Triptych', const [Rect.fromLTWH(0, 0, .5, .66), Rect.fromLTWH(0, .66, .5, .34), Rect.fromLTWH(.5, 0, .5, 1)]),
  _Layout('Four Grid', _grid(2, 2)),
  _Layout('Four Columns', _cols(4)),
  _Layout('Four Rows', _rows(4)),
  _Layout('Four Mosaic', const [
    Rect.fromLTWH(0, 0, .6, .62),
    Rect.fromLTWH(.6, 0, .4, .31),
    Rect.fromLTWH(.6, .31, .4, .31),
    Rect.fromLTWH(0, .62, 1, .38),
  ]),
  _Layout('Four Feature', const [
    Rect.fromLTWH(0, 0, 1, .62),
    Rect.fromLTWH(0, .62, .34, .38),
    Rect.fromLTWH(.34, .62, .33, .38),
    Rect.fromLTWH(.67, .62, .33, .38),
  ]),
  _Layout('Five Mosaic', const [
    Rect.fromLTWH(0, 0, .62, .62),
    Rect.fromLTWH(.62, 0, .38, .31),
    Rect.fromLTWH(.62, .31, .38, .31),
    Rect.fromLTWH(0, .62, .5, .38),
    Rect.fromLTWH(.5, .62, .5, .38),
  ]),
  _Layout('Five Feature', const [
    Rect.fromLTWH(0, 0, 1, .6),
    Rect.fromLTWH(0, .6, .25, .4),
    Rect.fromLTWH(.25, .6, .25, .4),
    Rect.fromLTWH(.5, .6, .25, .4),
    Rect.fromLTWH(.75, .6, .25, .4),
  ]),
  _Layout('Five Columns', _cols(5)),
  _Layout('Centre Hero', const [
    Rect.fromLTWH(0, 0, .5, 1),
    Rect.fromLTWH(.5, 0, .25, .5),
    Rect.fromLTWH(.75, 0, .25, .5),
    Rect.fromLTWH(.5, .5, .25, .5),
    Rect.fromLTWH(.75, .5, .25, .5),
  ]),
  _Layout('Six Grid', _grid(3, 2)),
  _Layout('Six Tall', _grid(2, 3)),
  _Layout('Six Mosaic', const [
    Rect.fromLTWH(0, 0, .6, .62),
    Rect.fromLTWH(.6, 0, .4, .31),
    Rect.fromLTWH(.6, .31, .4, .31),
    Rect.fromLTWH(0, .62, .34, .38),
    Rect.fromLTWH(.34, .62, .33, .38),
    Rect.fromLTWH(.67, .62, .33, .38),
  ]),
  _Layout('Seven Feature', const [
    Rect.fromLTWH(0, 0, 1, .5),
    Rect.fromLTWH(0, .5, 1 / 3, .25),
    Rect.fromLTWH(1 / 3, .5, 1 / 3, .25),
    Rect.fromLTWH(2 / 3, .5, 1 / 3, .25),
    Rect.fromLTWH(0, .75, 1 / 3, .25),
    Rect.fromLTWH(1 / 3, .75, 1 / 3, .25),
    Rect.fromLTWH(2 / 3, .75, 1 / 3, .25),
  ]),
  _Layout('Nine Grid', _grid(3, 3)),
];

class _Bg {
  final String name;
  final Color color;
  const _Bg(this.name, this.color);
}

const List<_Bg> _backgrounds = [
  _Bg('Ink', Color(0xFF0B0D11)),
  _Bg('White', Color(0xFFF7F5F0)),
  _Bg('Cream', Color(0xFFF1E7D6)),
  _Bg('Charcoal', Color(0xFF22262E)),
  _Bg('Sage', Color(0xFF8A9A88)),
  _Bg('Navy', Color(0xFF1D2B3A)),
  _Bg('Blush', Color(0xFFDDB7AE)),
  _Bg('Amber', Color(0xFFB8732A)),
];

class CollageTool extends StatefulWidget {
  const CollageTool({super.key});
  @override
  State<CollageTool> createState() => _CollageToolState();
}

class _CollageToolState extends State<CollageTool> {
  final GlobalKey _captureKey = GlobalKey();

  int _layoutIdx = 3; // Hero Left
  int _sel = 0;
  List<PhotoData> _photos = [];
  List<double> _zoom = [];
  List<double> _panX = [];
  List<double> _panY = [];
  double _gap = 6;
  double _outer = 10;
  double _radius = 12;
  int _bgIdx = 0;

  _Layout get _layout => _layouts[_layoutIdx];

  @override
  void initState() {
    super.initState();
    _fill(_layout.count);
  }

  void _fill(int n) {
    _photos = [for (var i = 0; i < n; i++) SamplePhotos.at(i)];
    _zoom = List<double>.filled(n, 1);
    _panX = List<double>.filled(n, 0);
    _panY = List<double>.filled(n, 0);
    _sel = 0;
  }

  void _selectLayout(int i) {
    setState(() {
      final old = _photos;
      final oldZ = _zoom, oldX = _panX, oldY = _panY;
      _layoutIdx = i;
      final n = _layouts[i].count;
      _photos = List<PhotoData>.generate(n, (k) => k < old.length ? old[k] : SamplePhotos.at(k));
      _zoom = List<double>.generate(n, (k) => k < oldZ.length ? oldZ[k] : 1);
      _panX = List<double>.generate(n, (k) => k < oldX.length ? oldX[k] : 0);
      _panY = List<double>.generate(n, (k) => k < oldY.length ? oldY[k] : 0);
      _sel = _sel.clamp(0, n - 1);
    });
  }

  Future<void> _pickForSelected() async {
    final p = await showPhotoLibraryPicker(context, title: 'Replace selected collage cell', importLabel: 'Import from device');
    if (p == null || !mounted) return;
    setState(() {
      _photos[_sel] = p;
      _zoom[_sel] = 1;
      _panX[_sel] = 0;
      _panY[_sel] = 0;
    });
  }

  void _nextSampleForSelected() {
    if (SamplePhotos.samples.isEmpty) return;
    final cur = _photos[_sel].name;
    final idx = SamplePhotos.samples.indexWhere((s) => s.name == cur);
    final next = SamplePhotos.samples[(idx + 1) % SamplePhotos.samples.length];
    setState(() {
      _photos[_sel] = next;
      _zoom[_sel] = 1;
      _panX[_sel] = 0;
      _panY[_sel] = 0;
    });
  }

  void _shuffleAll() {
    setState(() {
      final n = _layout.count;
      final off = SamplePhotos.samples.isEmpty ? 0 : DateTime.now().millisecondsSinceEpoch % SamplePhotos.samples.length;
      for (var i = 0; i < n; i++) {
        _photos[i] = SamplePhotos.at(i + off);
        _zoom[i] = 1;
        _panX[i] = 0;
        _panY[i] = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = _layout.count;
    final sel = _sel.clamp(0, n - 1);
    return ToolScaffold(
      title: 'Collage Studio',
      subtitle: '24 layouts · per-photo pan & zoom · rounded gaps',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(child: AspectRatio(aspectRatio: 1, child: _preview())),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(7)),
                      child: Text('Cell ${sel + 1} of $n',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.amber)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_photos[sel].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: GhostButton(
                        label: 'Sample',
                        icon: Icons.auto_awesome_rounded,
                        small: true,
                        color: AppColors.cyan,
                        onPressed: _nextSampleForSelected,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'Pick Photo',
                        icon: Icons.add_photo_alternate_outlined,
                        small: true,
                        onPressed: _pickForSelected,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'Shuffle',
                        icon: Icons.shuffle_rounded,
                        small: true,
                        color: AppColors.amber,
                        onPressed: _shuffleAll,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ParamSlider(
                  label: 'Cell ${sel + 1} · zoom',
                  value: _zoom[sel],
                  min: 1,
                  max: 3,
                  divisions: 20,
                  valueText: '${_zoom[sel].toStringAsFixed(2)}×',
                  icon: Icons.zoom_in_rounded,
                  accent: AppColors.amber,
                  onReset: _zoom[sel] == 1 ? null : () => setState(() => _zoom[sel] = 1),
                  onChanged: (v) => setState(() => _zoom[sel] = v),
                ),
                ParamSlider(
                  label: 'Cell ${sel + 1} · pan horizontal',
                  value: _panX[sel],
                  min: -1,
                  max: 1,
                  divisions: 20,
                  valueText: _panX[sel].toStringAsFixed(2),
                  icon: Icons.swap_horiz_rounded,
                  accent: AppColors.cyan,
                  onReset: _panX[sel] == 0 ? null : () => setState(() => _panX[sel] = 0),
                  onChanged: (v) => setState(() => _panX[sel] = v),
                ),
                ParamSlider(
                  label: 'Cell ${sel + 1} · pan vertical',
                  value: _panY[sel],
                  min: -1,
                  max: 1,
                  divisions: 20,
                  valueText: _panY[sel].toStringAsFixed(2),
                  icon: Icons.swap_vert_rounded,
                  accent: AppColors.cyan,
                  onReset: _panY[sel] == 0 ? null : () => setState(() => _panY[sel] = 0),
                  onChanged: (v) => setState(() => _panY[sel] = v),
                ),
                const Text('Tap any cell in the preview to select it, then zoom or pan that photo.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(
              children: [
                ParamSlider(
                  label: 'Corner radius',
                  value: _radius,
                  min: 0,
                  max: 34,
                  divisions: 17,
                  valueText: _radius.round().toString(),
                  icon: Icons.rounded_corner_rounded,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _radius = v),
                ),
                ParamSlider(
                  label: 'Gap between photos',
                  value: _gap,
                  min: 0,
                  max: 18,
                  divisions: 18,
                  valueText: _gap.round().toString(),
                  icon: Icons.grid_view_rounded,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _gap = v),
                ),
                ParamSlider(
                  label: 'Outer border',
                  value: _outer,
                  min: 0,
                  max: 34,
                  divisions: 17,
                  valueText: _outer.round().toString(),
                  icon: Icons.border_outer_rounded,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _outer = v),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('BACKGROUND',
                        style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _backgrounds.length; i++)
                      GestureDetector(
                        onTap: () => setState(() => _bgIdx = i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: i == _bgIdx ? AppColors.amber.withValues(alpha: 0.12) : AppColors.card,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: i == _bgIdx ? AppColors.amber : AppColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: _backgrounds[i].color,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white24),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(_backgrounds[i].name,
                                  style: TextStyle(
                                      fontSize: 11, fontWeight: i == _bgIdx ? FontWeight.w800 : FontWeight.w500, color: AppColors.text)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 6),
            child: Text('LAYOUTS · 24',
                style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
          SizedBox(
            height: 86,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _layouts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final l = _layouts[i];
                final selL = i == _layoutIdx;
                return GestureDetector(
                  onTap: () => _selectLayout(i),
                  child: Container(
                    width: 78,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: selL ? AppColors.amber.withValues(alpha: 0.12) : AppColors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: selL ? AppColors.amber : AppColors.border, width: selL ? 1.5 : 1),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: CustomPaint(painter: _LayoutPreviewPainter(l.rects, selL ? AppColors.amber : AppColors.muted)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(l.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 8.5, fontWeight: selL ? FontWeight.w800 : FontWeight.w500, color: selL ? AppColors.amber : AppColors.muted)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Export collage',
            subtitle: 'Square 1:1 layout · baked at your chosen resolution',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_collage_${_layout.name.toLowerCase().replaceAll(' ', '_')}',
              saveLabel: 'Export Collage',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Every layout is a vector grid on a square canvas, so exports stay pin-sharp up to 4K. Zoom and pan each cell independently to perfect the crop — the sample photos rotate for every cell.',
            color: AppColors.cyan,
            icon: Icons.dashboard_customize_outlined,
          ),
        ],
      ),
    );
  }

  Widget _preview() {
    return LayoutBuilder(builder: (context, c) {
      final side = c.maxWidth;
      final avail = side - 2 * _outer;
      final rects = _layout.rects;
      final i = _sel.clamp(0, rects.length - 1);
      final r = rects[i];
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          RepaintBoundary(
            key: _captureKey,
            child: SizedBox(width: side, height: side, child: _canvas(side)),
          ),
          // Selection ring sits outside the capture boundary (never exported).
          Positioned(
            left: _outer + r.left * avail + _gap / 2,
            top: _outer + r.top * avail + _gap / 2,
            width: (r.width * avail - _gap).clamp(4.0, side),
            height: (r.height * avail - _gap).clamp(4.0, side),
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_radius),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.6),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _canvas(double side) {
    final avail = side - 2 * _outer;
    final rects = _layout.rects;
    return Container(
      color: _backgrounds[_bgIdx].color,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          for (var i = 0; i < rects.length; i++)
            Positioned(
              left: _outer + rects[i].left * avail + _gap / 2,
              top: _outer + rects[i].top * avail + _gap / 2,
              width: (rects[i].width * avail - _gap).clamp(4.0, side),
              height: (rects[i].height * avail - _gap).clamp(4.0, side),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _sel = i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_radius),
                  child: ClipRect(
                    child: Transform.scale(
                      scale: _zoom[i],
                      alignment: Alignment(_panX[i], _panY[i]),
                      child: PhotoView(bytes: _photos[i].bytes, fit: BoxFit.cover),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LayoutPreviewPainter extends CustomPainter {
  final List<Rect> rects;
  final Color color;
  const _LayoutPreviewPainter(this.rects, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color.withValues(alpha: 0.55);
    final g = 1.6;
    for (final r in rects) {
      final rect = Rect.fromLTWH(r.left * size.width + g / 2, r.top * size.height + g / 2, r.width * size.width - g, r.height * size.height - g);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1.5)), p);
    }
  }

  @override
  bool shouldRepaint(covariant _LayoutPreviewPainter old) => old.rects != rects || old.color != color;
}
