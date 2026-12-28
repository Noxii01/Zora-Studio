import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/editing/presets.dart';
import '../../../core/editing/tone_adjustments.dart';
import '../../../core/editing/tone_processor.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

/// Before / After comparison tool: original photo vs a preset-graded version
/// revealed through a draggable wipe, circle peek or soft fade.
class BeforeAfterTool extends ConsumerStatefulWidget {
  const BeforeAfterTool({super.key});
  @override
  ConsumerState<BeforeAfterTool> createState() => _BeforeAfterToolState();
}

class _BeforeAfterToolState extends ConsumerState<BeforeAfterTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _presetSearch = TextEditingController();

  PhotoData _photo = SamplePhotos.primary;
  PresetDef _preset = builtInPresets.first;
  String _category = 'All';
  String _style = 'Vertical Wipe';
  double _strength = 100;
  double _split = 50;
  bool _showLabels = true;
  bool _swap = false;
  double _aspect = 4 / 3;
  String _query = '';

  Uint8List? _deepBytes;
  int _deepToken = 0;
  Timer? _deepTimer;
  bool _deepBusy = false;

  static const List<String> _styles = ['Vertical Wipe', 'Horizontal Wipe', 'Circle Peek', 'Soft Fade'];

  ToneAdjustments get _effective =>
      ToneAdjustments.lerp(ToneAdjustments.identity, _preset.adj, _strength / 100);

  @override
  void initState() {
    super.initState();
    _loadPhoto(_photo);
  }

  @override
  void dispose() {
    _deepTimer?.cancel();
    _presetSearch.dispose();
    super.dispose();
  }

  Future<void> _loadPhoto(PhotoData p) async {
    setState(() {
      _photo = p;
      _deepBytes = null;
    });
    try {
      final img = await decodeUiImage(p.bytes);
      final w = img.width, h = img.height;
      img.dispose();
      if (!mounted || w <= 0 || h <= 0) return;
      setState(() => _aspect = (w / h).clamp(0.5, 3.2).toDouble());
    } catch (_) {}
    _scheduleDeep();
  }

  void _scheduleDeep() {
    _deepTimer?.cancel();
    final eff = _effective;
    if (!eff.hasCustomCurve && !eff.hasHsl) {
      setState(() {
        _deepBytes = null;
        _deepBusy = false;
        _deepToken++;
      });
      return;
    }
    setState(() => _deepBusy = true);
    _deepTimer = Timer(const Duration(milliseconds: 240), () async {
      final token = ++_deepToken;
      final bytes = await runDeepPipeline(_photo.bytes, eff, maxDim: 1400);
      if (!mounted || token != _deepToken) return;
      setState(() {
        _deepBytes = bytes;
        _deepBusy = false;
      });
    });
  }

  void _selectPreset(PresetDef p) {
    setState(() => _preset = p);
    _scheduleDeep();
  }

  void _openInPro() {
    ref.read(appStateProvider.notifier).handoffToProEditor(_preset.adj, _preset.name, _strength / 100);
    context.push('/tool/pro_tone');
  }

  void _setSplitFrom(Offset local, double w, double h) {
    final frac = _style == 'Horizontal Wipe' ? local.dy / (h <= 0 ? 1 : h) : local.dx / (w <= 0 ? 1 : w);
    setState(() => _split = (frac * 100).clamp(0.0, 100.0));
  }

  @override
  Widget build(BuildContext context) {
    final eff = _effective;
    final cats = ['All', ...presetCategories];
    final q = _query.trim().toLowerCase();
    final list = builtInPresets
        .where((p) => _category == 'All' || p.category == _category)
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.category.toLowerCase().contains(q))
        .toList();
    return ToolScaffold(
      title: 'Before / After',
      subtitle: 'Draggable comparison · original vs preset grade · 4 styles',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: AspectRatio(
              aspectRatio: _aspect,
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth, h = c.maxHeight;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _setSplitFrom(d.localPosition, w, h),
                  onPanStart: (d) => _setSplitFrom(d.localPosition, w, h),
                  onPanUpdate: (d) => _setSplitFrom(d.localPosition, w, h),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        key: _captureKey,
                        child: AspectRatio(
                          aspectRatio: _aspect,
                          child: _comparison(eff),
                        ),
                      ),
                      // Drag handle: lives outside the capture boundary so it
                      // never appears in exported comparisons.
                      IgnorePointer(child: _dragHandle(w, h)),
                    ],
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.touch_app_outlined, size: 13, color: AppColors.muted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _style == 'Circle Peek'
                      ? 'Drag or tap the preview to move the circle reveal.'
                      : 'Drag or tap the preview to move the comparison split.',
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
                ),
              ),
              if (_deepBusy) const TinyTag('RENDERING…', color: AppColors.amber),
            ],
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _loadPhoto),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: _styles,
                  selected: _style,
                  accent: AppColors.cyan,
                  onSelected: (s) => setState(() => _style = s),
                ),
                ParamSlider(
                  label: _style == 'Circle Peek' ? 'Circle size' : 'Split position',
                  value: _split,
                  min: 4,
                  max: 96,
                  divisions: 46,
                  valueText: '${_split.round()}%',
                  icon: _style == 'Circle Peek' ? Icons.circle_outlined : Icons.swap_horiz_rounded,
                  accent: AppColors.amber,
                  onReset: _split == 50 ? null : () => setState(() => _split = 50),
                  onChanged: (v) => setState(() => _split = v),
                ),
                ParamSlider(
                  label: 'Grade strength',
                  value: _strength,
                  min: 0,
                  max: 100,
                  divisions: 40,
                  valueText: '${_strength.round()}%',
                  icon: Icons.tune_rounded,
                  accent: AppColors.amber,
                  onReset: _strength == 100 ? null : () => setState(() => _strength = 100),
                  onChanged: (v) {
                    setState(() => _strength = v);
                    _scheduleDeep();
                  },
                ),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text('BEFORE / AFTER labels', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ),
                          Switch(
                            value: _showLabels,
                            activeTrackColor: AppColors.amber,
                            onChanged: (v) => setState(() => _showLabels = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    GhostButton(
                      label: _swap ? 'Graded left' : 'Original left',
                      icon: Icons.swap_horiz_rounded,
                      small: true,
                      color: AppColors.cyan,
                      onPressed: () => setState(() => _swap = !_swap),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('AFTER · ${_preset.name}',
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text('${_preset.category} · ${_preset.description}',
                              style: const TextStyle(fontSize: 11, color: AppColors.muted, height: 1.35)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const TinyTag('PRESET', color: AppColors.amber),
                  ],
                ),
                const SizedBox(height: 8),
                PrimaryButton(
                  label: 'Open Grade in Pro Tone Editor',
                  icon: Icons.tune_rounded,
                  color: AppColors.cyan,
                  onPressed: _openInPro,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Sends this preset and strength straight to the Pro Editor as editable sliders — fine-tune it, save your own version, or export up to 4K.',
                  style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 6),
            child: Text('BEFORE / AFTER PRESET',
                style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
          AppField(
            hint: 'Search presets…',
            controller: _presetSearch,
            onChanged: (v) => setState(() => _query = v),
            suffix: const Icon(Icons.search_rounded, size: 18, color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          SegPills<String>(
            options: cats,
            selected: _category,
            labelOf: (c) => c == 'All' ? 'All 49' : c,
            accent: AppColors.amber,
            onSelected: (c) => setState(() => _category = c),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final p in list) _presetTile(p)],
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No presets match that search.', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Export comparison',
            subtitle: 'Bakes the split, grade and labels into one share-ready PNG',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_before_after_${_preset.name.toLowerCase().replaceAll(' ', '_')}',
              saveLabel: 'Export Before / After',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Before / After puts the untouched original beside a preset-graded version with a draggable curtain. Use Vertical or Horizontal Wipe for social posts, Circle Peek for a reveal teaser, or Soft Fade for a gentle blend. Labels, split and grade are baked into the export at 1080p, 2K or 4K.',
            color: AppColors.amber,
            icon: Icons.compare_rounded,
          ),
        ],
      ),
    );
  }

  Widget _presetTile(PresetDef p) {
    final sel = p.name == _preset.name;
    return GestureDetector(
      onTap: () => _selectPreset(p),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 150,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.14) : AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border, width: sel ? 1.4 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: sel ? AppColors.amber : AppColors.muted.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                          color: sel ? AppColors.amber : AppColors.text)),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(p.category, style: const TextStyle(fontSize: 9.5, color: AppColors.muted, letterSpacing: 0.3)),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- comparison
  Widget _comparison(ToneAdjustments eff) {
    final r = (_split / 100).clamp(0.0, 1.0);
    final original = PhotoView(bytes: _photo.bytes);
    final graded = ColorFiltered(
      colorFilter: ColorFilter.matrix(eff.toMatrix()),
      child: _deepBytes != null
          ? Image.memory(_deepBytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : PhotoView(bytes: _photo.bytes),
    );
    final bottom = _swap ? graded : original;
    final top = _swap ? original : graded;

    Widget topLayer;
    if (_style == 'Soft Fade') {
      // Smooth blend centred on the handle. The feather narrows near the
      // frame edges so the handle always sits in the middle of the fade.
      final soft = math.min(0.14, math.min(r, 1 - r)).clamp(0.0, 0.5).toDouble();
      final s0 = (r - soft).clamp(0.0, 1.0);
      final s1 = (r + soft).clamp(0.0, 1.0);
      topLayer = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          // Mask is transparent on the left (bottom layer = BEFORE shows
          // through) and opaque on the right (top layer = AFTER shows),
          // matching the vertical wipe's left/right semantics.
          colors: const [
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
          ],
          stops: [0.0, s0, s1, 1.0],
        ).createShader(rect),
        child: top,
      );
    } else {
      topLayer = ClipPath(
        clipper: _CompareClipper(_style, r),
        child: top,
      );
    }

    // The label of the layer that sits on the visible side of the handle.
    final leftOrTopIsSwapped = _swap; // swapped => AFTER (graded) is the bottom layer
    return Stack(
      fit: StackFit.expand,
      children: [
        bottom,
        topLayer,
        if (_showLabels) ...[
          Positioned(
            left: 10,
            top: 10,
            child: _labelChip(_swap ? 'AFTER' : 'BEFORE', emphasized: leftOrTopIsSwapped),
          ),
          if (_style == 'Horizontal Wipe')
            Positioned(
              right: 10,
              bottom: 10,
              child: _labelChip(_swap ? 'BEFORE' : 'AFTER', emphasized: !leftOrTopIsSwapped),
            )
          else
            Positioned(
              right: 10,
              top: 10,
              child: _labelChip(_swap ? 'BEFORE' : 'AFTER', emphasized: !leftOrTopIsSwapped),
            ),
        ],
      ],
    );
  }

  Widget _labelChip(String text, {required bool emphasized}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xB805070A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: emphasized ? AppColors.amber.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: emphasized ? AppColors.amber : Colors.white.withValues(alpha: 0.9),
        ),
      ),
    );
  }

  Widget _dragHandle(double w, double h) {
    final r = (_split / 100).clamp(0.0, 1.0);
    if (_style == 'Circle Peek') {
      final cy = h / 2;
      final radius = r * 0.72 * math.max(w, h) * 0.82;
      final cx = w / 2;
      final dia = radius * 2 + 2.4;
      return Stack(
        children: [
          Positioned(
            left: (cx - radius - 1.2).clamp(0.0, math.max(0.0, w - dia)),
            top: (cy - radius - 1.2).clamp(0.0, math.max(0.0, h - dia)),
            width: dia.clamp(0.0, w),
            height: dia.clamp(0.0, h),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 2.2),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8)],
              ),
            ),
          ),
        ],
      );
    }
    final horizontal = _style == 'Horizontal Wipe';
    final x = horizontal ? w / 2 : w * r;
    final y = horizontal ? h * r : h / 2;
    return Stack(
      children: [
        Positioned(
          left: horizontal ? 0 : (x - 1).clamp(0.0, w - 2),
          top: horizontal ? (y - 1).clamp(0.0, h - 2) : 0,
          width: horizontal ? w : 2,
          height: horizontal ? 2 : h,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 5)],
            ),
          ),
        ),
        Positioned(
          left: (x - 17).clamp(0.0, w - 34),
          top: (y - 17).clamp(0.0, h - 34),
          width: 34,
          height: 34,
          child: CustomPaint(painter: _HandlePainter(horizontal: horizontal)),
        ),
      ],
    );
  }

}

class _CompareClipper extends CustomClipper<Path> {
  final String style;
  final double r;
  const _CompareClipper(this.style, this.r);

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final p = Path();
    // The clipped "top" layer always sits on the far side of the handle:
    // right of a vertical wipe, below a horizontal wipe, inside the circle.
    switch (style) {
      case 'Horizontal Wipe':
        p.addRect(Rect.fromLTRB(0, h * r, w, h));
        break;
      case 'Circle Peek':
        final radius = r * 0.72 * math.max(w, h) * 0.82;
        p.addOval(Rect.fromCircle(center: Offset(w / 2, h / 2), radius: radius));
        break;
      default: // Vertical Wipe
        p.addRect(Rect.fromLTRB(w * r, 0, w, h));
    }
    return p;
  }

  @override
  bool shouldReclip(covariant _CompareClipper old) => old.style != style || old.r != r;
}

class _HandlePainter extends CustomPainter {
  final bool horizontal;
  const _HandlePainter({required this.horizontal});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(c, r - 1, Paint()..color = Colors.white.withValues(alpha: 0.96));
    final stroke = Paint()
      ..color = const Color(0xFF15181E)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (horizontal) {
      canvas.drawLine(Offset(c.dx - 5, c.dy - 4), Offset(c.dx, c.dy - 9), stroke);
      canvas.drawLine(Offset(c.dx, c.dy - 9), Offset(c.dx + 5, c.dy - 4), stroke);
      canvas.drawLine(Offset(c.dx - 5, c.dy + 4), Offset(c.dx, c.dy + 9), stroke);
      canvas.drawLine(Offset(c.dx, c.dy + 9), Offset(c.dx + 5, c.dy + 4), stroke);
    } else {
      canvas.drawLine(Offset(c.dx - 4, c.dy - 5), Offset(c.dx - 9, c.dy), stroke);
      canvas.drawLine(Offset(c.dx - 9, c.dy), Offset(c.dx - 4, c.dy + 5), stroke);
      canvas.drawLine(Offset(c.dx + 4, c.dy - 5), Offset(c.dx + 9, c.dy), stroke);
      canvas.drawLine(Offset(c.dx + 9, c.dy), Offset(c.dx + 4, c.dy + 5), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _HandlePainter old) => old.horizontal != horizontal;
}
