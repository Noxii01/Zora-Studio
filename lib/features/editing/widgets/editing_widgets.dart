import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/theme/app_theme.dart';

/// Compact RGB + luma histogram overlay for the editor preview.
class HistogramOverlay extends StatelessWidget {
  final HistogramData data;
  final double width, height;
  const HistogramOverlay({super.key, required this.data, this.width = 128, this.height = 50});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xAA05070A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: data.isEmpty
          ? const Center(child: Text('—', style: TextStyle(fontSize: 10, color: Colors.white54)))
          : CustomPaint(painter: _HistogramPainter(data)),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  final HistogramData d;
  _HistogramPainter(this.d);

  @override
  void paint(Canvas canvas, Size size) {
    final n = d.luma.length;
    if (n == 0) return;
    final w = size.width, h = size.height;
    final peak = math.max(1, d.peak).toDouble();
    Path pathOf(List<int> vals) {
      final path = Path()..moveTo(0, h);
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1) * w;
        final y = h - (vals[i] / peak).clamp(0.0, 1.0) * (h - 3);
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      return path;
    }

    // Luma silhouette first, then additive R/G/B traces on top.
    canvas.drawPath(pathOf(d.luma), Paint()..color = Colors.white.withValues(alpha: 0.22));
    final channels = [
      (d.r, const Color(0xFFFF6B6B)),
      (d.g, const Color(0xFF6BFF9A)),
      (d.b, const Color(0xFF6BB8FF)),
    ];
    for (final ch in channels) {
      canvas.drawPath(
        pathOf(ch.$1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeJoin = StrokeJoin.round
          ..blendMode = BlendMode.plus
          ..color = ch.$2.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter old) => !identical(old.d, d);
}

/// Draggable RGB tone-curve editor.
/// - Drag a point to reshape the curve.
/// - Tap empty space to add a control point.
/// - Double-tap a point to remove it (endpoints are kept).
class ToneCurveEditor extends StatefulWidget {
  final List<Offset> points;
  final ValueChanged<List<Offset>> onChanged;
  final double height;
  const ToneCurveEditor({super.key, required this.points, required this.onChanged, this.height = 230});

  @override
  State<ToneCurveEditor> createState() => _ToneCurveEditorState();
}

class _ToneCurveEditorState extends State<ToneCurveEditor> {
  int? _active;
  Size _size = const Size(300, 230);

  Offset _toCanvas(Offset norm) => Offset(norm.dx * _size.width, (1 - norm.dy) * _size.height);
  Offset _toNorm(Offset local) =>
      Offset((local.dx / _size.width).clamp(0.0, 1.0), (1 - local.dy / _size.height).clamp(0.0, 1.0));

  int? _nearest(Offset local, {double radius = 26}) {
    int? best;
    var bestD = radius;
    for (var i = 0; i < widget.points.length; i++) {
      final d = (_toCanvas(widget.points[i]) - local).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _down(Offset local) {
    var idx = _nearest(local);
    if (idx == null) {
      final n = _toNorm(local);
      final nx = n.dx.clamp(0.03, 0.97);
      final pts = [...widget.points, Offset(nx, n.dy)]..sort((a, b) => a.dx.compareTo(b.dx));
      idx = pts.indexWhere((p) => p.dx == nx && p.dy == n.dy);
      widget.onChanged(pts);
    }
    setState(() => _active = idx);
  }

  void _update(Offset local) {
    if (_active == null) return;
    final pts = List<Offset>.from(widget.points);
    final i = _active!.clamp(0, pts.length - 1);
    final n = _toNorm(local);
    double nx = n.dx;
    if (i == 0) {
      nx = 0;
    } else if (i == pts.length - 1) {
      nx = 1;
    } else {
      nx = nx.clamp(pts[i - 1].dx + 0.03, pts[i + 1].dx - 0.03);
    }
    pts[i] = Offset(nx, n.dy.clamp(0.0, 1.0));
    widget.onChanged(pts);
  }

  void _doubleTap(Offset local) {
    final idx = _nearest(local, radius: 30);
    if (idx == null || idx == 0 || idx == widget.points.length - 1) return;
    final pts = List<Offset>.from(widget.points)..removeAt(idx);
    widget.onChanged(pts);
    setState(() => _active = null);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(builder: (context, constraints) {
        _size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _down(d.localPosition),
          onTapUp: (_) => setState(() => _active = null),
          onPanStart: (d) => _down(d.localPosition),
          onPanUpdate: (d) => _update(d.localPosition),
          onPanEnd: (_) => setState(() => _active = null),
          onDoubleTapDown: (d) => _doubleTap(d.localPosition),
          child: CustomPaint(
            painter: _CurvePainter(widget.points, _active),
            child: const SizedBox.expand(),
          ),
        );
      }),
    );
  }
}

class _CurvePainter extends CustomPainter {
  final List<Offset> pts;
  final int? active;
  _CurvePainter(this.pts, this.active);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(12));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF0B0F15));
    // grid
    final grid = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = size.width * i / 4, y = size.height * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // diagonal reference
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 1,
    );
    // histogram backdrop (luma-ish)
    // curve
    final path = Path();
    const steps = 120;
    for (var i = 0; i <= steps; i++) {
      final x = i / steps;
      final y = evaluateCurve(pts, x).clamp(0.0, 1.0);
      final p = Offset(x * size.width, (1 - y) * size.height);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..color = AppColors.amber.withValues(alpha: 0.16),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = AppColors.amber,
    );
    // control points
    for (var i = 0; i < pts.length; i++) {
      final p = Offset(pts[i].dx * size.width, (1 - pts[i].dy) * size.height);
      final isActive = active == i;
      canvas.drawCircle(p, isActive ? 9 : 6.5, Paint()..color = AppColors.amber.withValues(alpha: 0.25));
      canvas.drawCircle(p, isActive ? 6 : 4.6, Paint()..color = AppColors.amber);
      canvas.drawCircle(p, isActive ? 6 : 4.6, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = const Color(0xFF0B0F15));
    }
    canvas.restore();
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppColors.border,
    );
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) => old.pts != pts || old.active != active;
}

/// Small section label used inside editing panels.
class PanelLabel extends StatelessWidget {
  final String text;
  const PanelLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 9.5, letterSpacing: 0.9, color: AppColors.muted, fontWeight: FontWeight.w800)),
      );
}
