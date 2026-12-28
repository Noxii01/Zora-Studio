import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../core/services/export_service.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class CarouselMakerTool extends StatefulWidget {
  const CarouselMakerTool({super.key});
  @override
  State<CarouselMakerTool> createState() => _CarouselMakerToolState();
}

class _CarouselMakerToolState extends State<CarouselMakerTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _captionCtl = TextEditingController(text: 'Golden hour in the Dolomites');

  PhotoData _photo = SamplePhotos.primary;
  String _mode = 'Seamless';
  int _slides = 3;
  int _slideIdx = 0;
  int _gridN = 3;
  String _frame = '16:9';
  String _letterStyle = 'Cinema';
  int _room = 0;
  String _frameColor = 'Black';
  int _longEdge = 2048;
  bool _busy = false;

  static const _modes = ['Seamless', 'Grid Cover', 'Letterbox', 'Wall Mockup'];
  static const _frames = ['16:9', '4:5', '1:1'];
  static const _letterStyles = ['Cinema', 'Polaroid', 'Magazine', 'Minimal'];
  static const _rooms = ['Warm Lounge', 'Gallery White', 'Sage Study', 'Midnight Den', 'Terracotta', 'Scandi'];
  static const _frameColors = ['Black', 'White', 'Oak', 'Gold'];

  @override
  void dispose() {
    _captionCtl.dispose();
    super.dispose();
  }

  void _setPhoto(PhotoData p) => setState(() {
        _photo = p;
        _slideIdx = 0;
      });

  double get _frameAspect {
    switch (_frame) {
      case '4:5':
        return 4 / 5;
      case '1:1':
        return 1;
      default:
        return 16 / 9;
    }
  }

  Future<void> _captureAndSave(String suffix) async {
    final msg = await ExportService.captureAndSave(
      _captureKey,
      filename: 'zora_${_mode.toLowerCase().replaceAll(' ', '_')}$suffix.png',
      targetLongEdge: _longEdge,
    );
    if (mounted) showToast(context, msg);
  }

  Future<void> _exportAllSlides() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _slideIdx = 0;
    });
    var saved = 0;
    try {
      for (var i = 0; i < _slides; i++) {
        setState(() => _slideIdx = i);
        await Future<void>.delayed(const Duration(milliseconds: 90));
        final bytes = await ExportService.capture(_captureKey, targetLongEdge: _longEdge);
        if (bytes == null) continue;
        await ExportService.saveBytes(bytes, filename: 'zora_seamless_slide_${i + 1}_of_$_slides.png');
        saved++;
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        showToast(context, '$saved slides exported');
      }
    }
  }

  Future<void> _exportGridTiles() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final full = await ExportService.capture(_captureKey, targetLongEdge: _longEdge);
      if (full == null) {
        if (mounted) showToast(context, 'Nothing to capture yet');
        return;
      }
      final decoded = img.decodeImage(full);
      if (decoded == null) {
        if (mounted) showToast(context, 'Could not decode the capture');
        return;
      }
      final tw = decoded.width ~/ _gridN;
      final th = decoded.height ~/ _gridN;
      var saved = 0;
      for (var r = 0; r < _gridN; r++) {
        for (var c = 0; c < _gridN; c++) {
          final tile = img.copyCrop(decoded, x: c * tw, y: r * th, width: tw, height: th);
          final png = img.encodePng(tile);
          await ExportService.saveBytes(png, filename: 'zora_grid_${r + 1}x${c + 1}.png');
          saved++;
        }
      }
      if (mounted) showToast(context, '$saved grid tiles exported');
    } catch (_) {
      if (mounted) showToast(context, 'Export failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      title: 'Carousel Maker',
      subtitle: 'Seamless slides, grid covers, letterbox & wall mockups',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegPills<String>(
            options: _modes,
            selected: _mode,
            labelOf: (m) => m == 'Grid Cover' ? 'Grid Cover' : m,
            accent: AppColors.amber,
            onSelected: (m) => setState(() {
              _mode = m;
              _slideIdx = 0;
            }),
          ),
          const SizedBox(height: 4),
          _preview(),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _setPhoto),
          const SizedBox(height: 8),
          _modeControls(),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('EXPORT RESOLUTION',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegPills<int>(
                  options: const [1080, 2048, 3840],
                  selected: _longEdge,
                  labelOf: (v) => v == 3840 ? '4K Ultra' : (v == 2048 ? '2K' : '1080p'),
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _longEdge = v),
                ),
                const SizedBox(height: 6),
                if (_mode == 'Seamless' && _slides > 1)
                  Row(
                    children: [
                      Expanded(
                        child: PrimaryButton(
                          label: _busy ? 'Exporting…' : 'Export this slide (${_slideIdx + 1}/$_slides)',
                          icon: Icons.download_rounded,
                          onPressed: _busy ? null : () => _captureAndSave('_slide${_slideIdx + 1}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GhostButton(
                          label: 'All $_slides slides',
                          icon: Icons.collections_rounded,
                          color: AppColors.cyan,
                          onPressed: _busy ? null : _exportAllSlides,
                        ),
                      ),
                    ],
                  )
                else if (_mode == 'Grid Cover')
                  Row(
                    children: [
                      Expanded(
                        child: PrimaryButton(
                          label: _busy ? 'Exporting…' : 'Export cover sheet',
                          icon: Icons.download_rounded,
                          onPressed: _busy ? null : () => _captureAndSave('_cover'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GhostButton(
                          label: 'All ${_gridN * _gridN} tiles',
                          icon: Icons.grid_view_rounded,
                          color: AppColors.cyan,
                          onPressed: _busy ? null : _exportGridTiles,
                        ),
                      ),
                    ],
                  )
                else
                  PrimaryButton(
                    label: _busy ? 'Rendering…' : 'Export PNG',
                    icon: Icons.download_rounded,
                    onPressed: _busy ? null : () => _captureAndSave(''),
                  ),
                const SizedBox(height: 6),
                const Text('Exports are saved to Photos on phones and downloaded on the web — always watermark-free.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          InfoBanner(_hint(), color: AppColors.amber, icon: Icons.lightbulb_outline_rounded),
        ],
      ),
    );
  }

  String _hint() {
    switch (_mode) {
      case 'Seamless':
        return 'One photo is sliced across 2–6 square slides. When a viewer swipes through your post, the slices line up into one continuous panorama. Export all slides and upload them in order.';
      case 'Grid Cover':
        return 'One photo is split into ${_gridN * _gridN} square tiles so your profile grid shows a single large image. Export the tiles and post them from last to first.';
      case 'Letterbox':
        return 'Frame your photo in a cinematic canvas with a caption bar. Choose the aspect ratio and one of four editorial layouts.';
      default:
        return 'See how the photo looks framed on a real wall. Pick a room, frame finish and add a caption — ideal for print shops or client previews.';
    }
  }

  // ---------------------------------------------------------------- preview
  Widget _preview() {
    Widget child;
    switch (_mode) {
      case 'Seamless':
        child = _seamlessView();
      case 'Grid Cover':
        child = _gridView();
      case 'Letterbox':
        child = _letterboxView();
      default:
        child = _wallView();
    }
    return PreviewFrame(child: child);
  }

  Widget _panel({required Widget child, List<Widget> overlay = const []}) {
    return Stack(
      children: [
        RepaintBoundary(key: _captureKey, child: child),
        ...overlay,
      ],
    );
  }

  Widget _seamlessView() {
    final n = _slides;
    final idx = _slideIdx.clamp(0, n - 1);
    final alignX = n <= 1 ? 0.0 : (idx / (n - 1)) * 2 - 1;
    final slide = AspectRatio(
      aspectRatio: 1,
      child: ClipRect(
        child: LayoutBuilder(builder: (context, c) {
          final pane = c.maxWidth;
          return OverflowBox(
            minWidth: pane * n,
            maxWidth: pane * n,
            minHeight: pane,
            maxHeight: pane,
            alignment: Alignment(alignX, 0),
            child: SizedBox(
              width: pane * n,
              height: pane,
              child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover),
            ),
          );
        }),
      ),
    );
    return _panel(
      child: slide,
      overlay: [
        Positioned(
          right: 10,
          top: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xB305070A), borderRadius: BorderRadius.circular(7)),
            child: Text('${idx + 1} / $n', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.text)),
          ),
        ),
      ],
    );
  }

  Widget _gridView() {
    final n = _gridN;
    return _panel(
      child: AspectRatio(
        aspectRatio: 1,
        child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover),
      ),
      overlay: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _GridLinesPainter(n)),
          ),
        ),
      ],
    );
  }

  Widget _letterboxView() {
    final cap = _captionCtl.text.trim();
    if (_letterStyle == 'Polaroid') {
      return AspectRatio(
        aspectRatio: _frameAspect,
        child: Container(
          color: const Color(0xFFF4F1EA),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: Column(
            children: [
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover))),
              SizedBox(
                height: 54,
                child: Center(
                  child: Text(
                    cap.isEmpty ? 'Golden hour in the Dolomites' : cap,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15, color: Color(0xFF2A2A2A), fontWeight: FontWeight.w600, fontStyle: FontStyle.italic),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_letterStyle == 'Magazine') {
      return AspectRatio(
        aspectRatio: _frameAspect,
        child: Container(
          color: const Color(0xFF101317),
          child: Column(
            children: [
              Expanded(child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover)),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: const BoxDecoration(
                  color: Color(0xFF101317),
                  border: Border(left: BorderSide(color: AppColors.amber, width: 3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(cap.isEmpty ? 'Golden hour in the Dolomites' : cap,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.text, letterSpacing: 0.2)),
                    ),
                    const SizedBox(width: 8),
                    const Text('ZORA · VOL. 01',
                        style: TextStyle(fontSize: 8.5, letterSpacing: 1.2, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_letterStyle == 'Minimal') {
      return AspectRatio(
        aspectRatio: _frameAspect,
        child: ColoredBox(
          color: const Color(0xFF000000),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(child: AspectRatio(aspectRatio: 16 / 10, child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover))),
          ),
        ),
      );
    }
    // Cinema: true letterbox bars with subtitle.
    return AspectRatio(
      aspectRatio: _frameAspect,
      child: ColoredBox(
        color: const Color(0xFF000000),
        child: Column(
          children: [
            AspectRatio(aspectRatio: 2.39 / 1, child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover)),
            Expanded(
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  cap.isEmpty ? 'Golden hour in the Dolomites' : cap,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFE9E3D6), fontWeight: FontWeight.w500, letterSpacing: 0.3),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wallView() {
    final room = _rooms[_room];
    Color wall, floor, accent;
    switch (room) {
      case 'Gallery White':
        wall = const Color(0xFFE7E4DD);
        floor = const Color(0xFFBDB5A6);
        accent = const Color(0xFF8C6A4A);
      case 'Sage Study':
        wall = const Color(0xFF7C8B79);
        floor = const Color(0xFF4B3A2B);
        accent = const Color(0xFFD9C7A3);
      case 'Midnight Den':
        wall = const Color(0xFF1C2533);
        floor = const Color(0xFF12161D);
        accent = const Color(0xFFF59E0B);
      case 'Terracotta':
        wall = const Color(0xFFB5674C);
        floor = const Color(0xFF5A3A2A);
        accent = const Color(0xFFF3D9B1);
      case 'Scandi':
        wall = const Color(0xFFEDE9E1);
        floor = const Color(0xFFC9A77C);
        accent = const Color(0xFF4C6B5C);
      default:
        wall = const Color(0xFF3D3731);
        floor = const Color(0xFF241B15);
        accent = const Color(0xFFE0A458);
    }
    Color frameC;
    switch (_frameColor) {
      case 'White':
        frameC = const Color(0xFFF1EEE8);
      case 'Oak':
        frameC = const Color(0xFFB98A55);
      case 'Gold':
        frameC = const Color(0xFFD4AF37);
      default:
        frameC = const Color(0xFF15171A);
    }
    final brightRoom = room == 'Gallery White' || room == 'Scandi';
    final cap = _captionCtl.text.trim();

    return AspectRatio(
      aspectRatio: 4 / 5,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [wall, wall.withValues(alpha: 0.86), wall.withValues(alpha: 0.7)],
                stops: const [0.0, 0.62, 0.8],
              ),
            ),
          ),
          // floor
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: 0.2,
              widthFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [floor.withValues(alpha: 0.85), floor],
                  ),
                ),
              ),
            ),
          ),
          // accent shape: side table + vase
          Positioned(
            right: 16,
            bottom: 44,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 26,
                  height: 30,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.85),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(12), bottom: Radius.circular(4)),
                  ),
                ),
                Container(width: 70, height: 5, decoration: BoxDecoration(color: floor.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(2))),
                Container(width: 5, height: 30, color: floor.withValues(alpha: 0.9)),
              ],
            ),
          ),
          // framed photo
          Align(
            alignment: const Alignment(0, -0.12),
            child: FractionallySizedBox(
              widthFactor: 0.6,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: brightRoom ? 0.28 : 0.5),
                          blurRadius: 26,
                          offset: const Offset(4, 14),
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      color: frameC,
                      child: Container(
                        color: const Color(0xFFF7F4EE),
                        padding: const EdgeInsets.all(9),
                        child: AspectRatio(
                          aspectRatio: 4 / 5,
                          child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: 64,
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xCCF7F4EE),
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 4, offset: const Offset(0, 2))],
                    ),
                    child: Center(
                      child: Text(
                        cap.isEmpty ? 'Dolomites' : cap,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 6, color: Color(0xFF333333), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0x9905070A), borderRadius: BorderRadius.circular(7)),
              child: Text('$room · $_frameColor frame', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white70)),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- controls
  Widget _modeControls() {
    final kids = <Widget>[];
    switch (_mode) {
      case 'Seamless':
        kids.addAll([
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Number of seamless slides',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<int>(
            options: const [2, 3, 4, 5, 6],
            selected: _slides,
            labelOf: (v) => '$v',
            accent: AppColors.amber,
            onSelected: (v) => setState(() {
              _slides = v;
              _slideIdx = _slideIdx.clamp(0, v - 1);
            }),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: 'Prev slide',
                  icon: Icons.chevron_left_rounded,
                  small: true,
                  color: _slideIdx > 0 ? AppColors.text : AppColors.muted,
                  onPressed: _slideIdx > 0 ? () => setState(() => _slideIdx--) : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('Slide ${_slideIdx + 1} of $_slides',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: GhostButton(
                  label: 'Next slide',
                  icon: Icons.chevron_right_rounded,
                  small: true,
                  color: _slideIdx < _slides - 1 ? AppColors.text : AppColors.muted,
                  onPressed: _slideIdx < _slides - 1 ? () => setState(() => _slideIdx++) : null,
                ),
              ),
            ],
          ),
        ]);
      case 'Grid Cover':
        kids.addAll([
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Profile grid size', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<int>(
            options: const [2, 3, 4],
            selected: _gridN,
            labelOf: (v) => '$v × $v',
            accent: AppColors.amber,
            onSelected: (v) => setState(() => _gridN = v),
          ),
          const SizedBox(height: 2),
          Text('The preview shows how the ${_gridN * _gridN} tiles line up on your profile grid. The bottom-right tile is posted first.',
              style: const TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4)),
        ]);
      case 'Letterbox':
        kids.addAll([
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Frame ratio', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<String>(
            options: _frames,
            selected: _frame,
            accent: AppColors.amber,
            onSelected: (v) => setState(() => _frame = v),
          ),
          const SizedBox(height: 4),
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Layout style', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<String>(
            options: _letterStyles,
            selected: _letterStyle,
            accent: AppColors.cyan,
            onSelected: (v) => setState(() => _letterStyle = v),
          ),
          const SizedBox(height: 6),
          AppField(
            label: 'Caption',
            hint: 'Golden hour in the Dolomites',
            controller: _captionCtl,
            onChanged: (_) => setState(() {}),
          ),
        ]);
      default:
        kids.addAll([
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Room', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<String>(
            options: _rooms,
            selected: _rooms[_room],
            accent: AppColors.amber,
            onSelected: (v) => setState(() => _room = _rooms.indexOf(v)),
          ),
          const SizedBox(height: 4),
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('Frame finish', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text)),
          ),
          SegPills<String>(
            options: _frameColors,
            selected: _frameColor,
            accent: AppColors.cyan,
            onSelected: (v) => setState(() => _frameColor = v),
          ),
          const SizedBox(height: 6),
          AppField(
            label: 'Mat caption',
            hint: 'Dolomites',
            controller: _captionCtl,
            onChanged: (_) => setState(() {}),
          ),
        ]);
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids),
    );
  }
}

class _GridLinesPainter extends CustomPainter {
  final int n;
  const _GridLinesPainter(this.n);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.88)
      ..strokeWidth = 1.6;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.4)
      ..strokeWidth = 3.2;
    for (var i = 1; i < n; i++) {
      final x = size.width * i / n;
      final y = size.height * i / n;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), shadow);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), shadow);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _GridLinesPainter old) => old.n != n;
}
