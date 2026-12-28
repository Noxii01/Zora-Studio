import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _RevealStyle {
  final String name;
  final String hint;
  const _RevealStyle(this.name, this.hint);
}

const List<_RevealStyle> _revealStyles = [
  _RevealStyle('Vertical Split', 'Classic left B&W / right colour curtain'),
  _RevealStyle('Horizontal Split', 'Colour rises from the bottom edge'),
  _RevealStyle('Diagonal Wipe', 'Slanted editorial wipe towards the top-left'),
  _RevealStyle('Circle Spotlight', 'Colour blooms from the centre'),
  _RevealStyle('Radial Wipe', 'Clock-face sweep starting at 12 o’clock'),
  _RevealStyle('Diamond', 'Faceted diamond reveal from the centre'),
  _RevealStyle('Film Slider', 'Vertical split with a camera-style divider handle'),
  _RevealStyle('Rounded Card', 'Colour sits inside a floating rounded card'),
  _RevealStyle('Polaroid Peek', 'A tilted instant print of the colour photo'),
  _RevealStyle('Venetian Blinds', 'Colour slides in behind seven slats'),
  _RevealStyle('Pill Reveal', 'A soft capsule of colour across the frame'),
  _RevealStyle('Arch Window', 'Colour revealed through a growing arch'),
  _RevealStyle('Soft Fade', 'Gentle gradient cross-fade from right to left'),
];

const List<String> _frames = ['None', 'Gallery', 'Polaroid', 'Editorial'];

const List<double> _bwMatrix = [
  0.2296, 0.7724, 0.0780, 0, -10,
  0.2296, 0.7724, 0.0780, 0, -10,
  0.2296, 0.7724, 0.0780, 0, -10,
  0, 0, 0, 1, 0,
];

class ColorRevealTool extends StatefulWidget {
  const ColorRevealTool({super.key});
  @override
  State<ColorRevealTool> createState() => _ColorRevealToolState();
}

class _ColorRevealToolState extends State<ColorRevealTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _captionCtl = TextEditingController(text: 'Colour, revealed.');

  PhotoData _photo = SamplePhotos.byName('Alpine');
  int _style = 0;
  double _reveal = 55;
  String _frame = 'None';

  @override
  void dispose() {
    _captionCtl.dispose();
    super.dispose();
  }

  bool get _polaroidLike => _frame == 'Polaroid' || _frame == 'Editorial';

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      title: 'Colour Reveal',
      subtitle: 'B&W to colour transitions · 13 reveal styles · frames',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: RepaintBoundary(
              key: _captureKey,
              child: _framed(),
            ),
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: (p) => setState(() => _photo = p)),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ParamSlider(
                  label: 'Colour reveal',
                  value: _reveal,
                  min: 0,
                  max: 100,
                  divisions: 50,
                  valueText: '${_reveal.round()}%',
                  icon: Icons.colorize_rounded,
                  accent: AppColors.amber,
                  onReset: _reveal == 55 ? null : () => setState(() => _reveal = 55),
                  onChanged: (v) => setState(() => _reveal = v),
                ),
                const SizedBox(height: 4),
                PrimaryButton(
                  label: 'Play reveal · 0 → 100%',
                  icon: Icons.play_arrow_rounded,
                  color: AppColors.cyan,
                  onPressed: _play,
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 6),
            child: Text('REVEAL STYLE',
                style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _revealStyles.length; i++) _styleTile(i),
            ],
          ),
          const SizedBox(height: 8),
          Text(_revealStyles[_style].hint, style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.35)),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Frame',
            subtitle: 'Finish the reveal as a framed print',
            icon: Icons.crop_rounded,
            accent: AppColors.violet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: _frames,
                  selected: _frame,
                  accent: AppColors.violet,
                  onSelected: (f) => setState(() => _frame = f),
                ),
                if (_polaroidLike) ...[
                  const SizedBox(height: 6),
                  AppField(
                    label: 'Frame caption',
                    hint: 'Colour, revealed.',
                    controller: _captionCtl,
                    onChanged: (_) => setState(() {}),
                  ),
                ] else
                  const Text('Gallery adds a clean white border. Choose Polaroid or Editorial to add a caption strip.',
                      style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export',
            subtitle: 'The reveal and frame are baked into the PNG',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_reveal_${_style + 1}',
              saveLabel: 'Export Reveal',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Colour Reveal turns a full-colour frame into a monochrome one with a growing window of colour. Use 50% for an editorial split, 70–80% for a teaser where the scene pops back to life, or animate the full sweep to show the moment colour arrives.',
            color: AppColors.amber,
            icon: Icons.auto_awesome_rounded,
          ),
        ],
      ),
    );
  }

  Future<void> _play() async {
    for (final v in [0.0, 20.0, 40.0, 60.0, 80.0, 100.0]) {
      if (!mounted) return;
      setState(() => _reveal = v);
      await Future<void>.delayed(const Duration(milliseconds: 140));
    }
  }

  Widget _styleTile(int i) {
    final sel = i == _style;
    return GestureDetector(
      onTap: () => setState(() => _style = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.14) : AppColors.card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border, width: sel ? 1.4 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: sel ? AppColors.amber : AppColors.muted.withValues(alpha: 0.5), shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(_revealStyles[i].name,
                style: TextStyle(fontSize: 11.5, fontWeight: sel ? FontWeight.w800 : FontWeight.w500, color: sel ? AppColors.amber : AppColors.text)),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- framing
  Widget _framed() {
    final stack = _revealStack();
    if (_frame == 'Gallery') {
      return AspectRatio(
        aspectRatio: 4 / 3,
        child: Container(
          color: const Color(0xFFF6F3ED),
          padding: const EdgeInsets.all(11),
          child: ClipRRect(borderRadius: BorderRadius.circular(2), child: stack),
        ),
      );
    }
    if (_frame == 'Polaroid') {
      return Container(
        color: const Color(0xFFF4F0E8),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(aspectRatio: 1, child: ClipRRect(borderRadius: BorderRadius.circular(2), child: stack)),
            SizedBox(
              height: 56,
              child: Center(
                child: Text(
                  _captionCtl.text.trim().isEmpty ? 'Colour, revealed.' : _captionCtl.text.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, color: Color(0xFF2B2B2B), fontStyle: FontStyle.italic, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (_frame == 'Editorial') {
      return AspectRatio(
        aspectRatio: 4 / 3.25,
        child: Container(
          color: const Color(0xFF12151B),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(
            children: [
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: stack)),
              const SizedBox(height: 9),
              Row(
                children: [
                  Container(width: 3, height: 18, color: AppColors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _captionCtl.text.trim().isEmpty ? 'Colour, revealed.' : _captionCtl.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: 0.1),
                    ),
                  ),
                  const Text('B&W → COLOUR', style: TextStyle(fontSize: 8.5, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return AspectRatio(aspectRatio: 4 / 3, child: stack);
  }

  // ---------------------------------------------------------------- reveal
  Widget _revealStack() {
    final r = (_reveal / 100).clamp(0.0, 1.0);
    final rw = (r * 1000).round() / 1000;
    final colorLayer = PhotoView(bytes: _photo.bytes);
    final bwLayer = ColorFiltered(
      colorFilter: const ColorFilter.matrix(_bwMatrix),
      child: PhotoView(bytes: _photo.bytes),
    );

    if (_style == 8) {
      // Polaroid Peek
      return LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            bwLayer,
            if (rw > 0.01)
              Positioned(
                right: 14,
                bottom: 14,
                child: Transform.rotate(
                  angle: -0.07,
                  child: Container(
                    width: (w * (0.2 + 0.42 * rw)).clamp(50.0, w * 0.8),
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F4EE),
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 6))],
                    ),
                    child: AspectRatio(aspectRatio: 1, child: ClipRRect(borderRadius: BorderRadius.circular(1), child: colorLayer)),
                  ),
                ),
              ),
          ],
        );
      });
    }

    if (_style == 12) {
      // Soft Fade
      final boundary = 1 - rw;
      final soft = 0.22;
      final stops = [(boundary - soft).clamp(0.0, 1.0), (boundary + soft).clamp(0.0, 1.0), 1.0];
      final double s0 = stops[0], s1 = stops[1];
      return Stack(
        fit: StackFit.expand,
        children: [
          bwLayer,
          if (rw > 0.01)
            rw >= 0.99
                ? colorLayer
                : ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (rect) => LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
                      stops: [s0, s1 <= s0 + 0.001 ? s0 + 0.001 : s1, 1.0],
                    ).createShader(rect),
                    child: colorLayer,
                  ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        bwLayer,
        if (rw > 0.001)
          ClipPath(
            clipper: _RevealClipper(_style, rw),
            child: colorLayer,
          ),
        if (_style == 6)
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _SliderHandlePainter(1 - rw))),
          ),
      ],
    );
  }
}

class _RevealClipper extends CustomClipper<Path> {
  final int style;
  final double r;
  _RevealClipper(this.style, this.r);

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2, cy = h / 2;
    final rw = r.clamp(0.0, 1.0);
    final p = Path();
    switch (style) {
      case 1: // horizontal
        p.addRect(Rect.fromLTRB(0, h * (1 - rw), w, h));
        break;
      case 2: // diagonal
        final topX = w - rw * w;
        final bottomX = w - rw * w * 1.35;
        p.moveTo(topX, 0);
        p.lineTo(w, 0);
        p.lineTo(w, h);
        p.lineTo(bottomX, h);
        p.close();
        break;
      case 3: // circle spotlight
        final radius = rw * 0.72 * math.sqrt(w * w + h * h);
        p.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: radius));
        break;
      case 4: // radial wipe
        final radius = math.sqrt(w * w + h * h) * 1.1;
        p.moveTo(cx, cy);
        p.arcTo(Rect.fromCircle(center: Offset(cx, cy), radius: radius), -math.pi / 2, 2 * math.pi * rw, false);
        p.close();
        break;
      case 5: // diamond
        final a = rw * w * 0.72, b = rw * h * 0.72;
        p.moveTo(cx, cy - b);
        p.lineTo(cx + a, cy);
        p.lineTo(cx, cy + b);
        p.lineTo(cx - a, cy);
        p.close();
        break;
      case 7: // rounded card
        final cw = w * (0.28 + 0.72 * rw), ch = h * (0.28 + 0.72 * rw);
        final rect = Rect.fromCenter(center: Offset(cx, cy), width: cw, height: ch);
        p.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(math.min(cw, ch) * 0.09)));
        break;
      case 9: // venetian blinds
        const n = 7;
        final sh = h / n;
        for (var i = 0; i < n; i++) {
          p.addRect(Rect.fromLTRB(0, i * sh, w * rw, i * sh + sh * 0.56));
        }
        break;
      case 10: // pill reveal
        final pw = w * (0.16 + 0.98 * rw);
        final ph = h * 0.5;
        final rect = Rect.fromCenter(center: Offset(cx - w * 0.06, cy), width: pw, height: ph);
        p.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(ph / 2)));
        break;
      case 11: // arch window
        final aw = w * (0.22 + 1.0 * rw);
        final top = h * (1 - 1.2 * rw);
        final rect = Rect.fromLTRB(cx - aw / 2, top, cx + aw / 2, h + 2);
        p.addRRect(RRect.fromRectAndCorners(rect, topLeft: Radius.circular(aw / 2), topRight: Radius.circular(aw / 2)));
        break;
      default: // 0, 6 → vertical split
        p.addRect(Rect.fromLTRB(w * (1 - rw), 0, w, h));
    }
    return p;
  }

  @override
  bool shouldReclip(covariant _RevealClipper old) => old.style != style || old.r != r;
}

class _SliderHandlePainter extends CustomPainter {
  final double xFrac; // 0..1 from left
  const _SliderHandlePainter(this.xFrac);

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * xFrac.clamp(0.0, 1.0);
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..strokeWidth = 2.2;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    final cy = size.height / 2;
    const r = 18.0;
    canvas.drawCircle(Offset(x, cy), r, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(Offset(x, cy), r - 1, Paint()..color = Colors.white.withValues(alpha: 0.95));
    final arrow = Paint()
      ..color = const Color(0xFF15181E)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    // left chevron
    canvas.drawLine(Offset(x - 4, cy - 5), Offset(x - 9, cy), arrow);
    canvas.drawLine(Offset(x - 9, cy), Offset(x - 4, cy + 5), arrow);
    // right chevron
    canvas.drawLine(Offset(x + 4, cy - 5), Offset(x + 9, cy), arrow);
    canvas.drawLine(Offset(x + 9, cy), Offset(x + 4, cy + 5), arrow);
  }

  @override
  bool shouldRepaint(covariant _SliderHandlePainter old) => old.xFrac != xFrac;
}
