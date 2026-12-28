import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/editing/tone_adjustments.dart';
import 'pc_theme.dart';

/// Interactive on-canvas layer for Lightroom-style masks.
///
/// It sits on top of the fitted photo (inside the zoomable canvas, outside the
/// histogram/export capture boundary) and lets the photographer:
/// * drag on the photo to place a new linear or radial gradient (or paint a
///   brush stroke) while a tool is armed via [drawKind];
/// * drag the pins of the selected mask to move / resize it;
/// * tap another mask's numbered pin to select it.
class PcMaskOverlay extends StatefulWidget {
  final MaskLayer? selected;
  final List<MaskLayer> masks;
  final MaskKind? drawKind;
  final double brushRadius; // brush radius as a fraction of image height
  final ValueChanged<List<Offset>> onUpdatePoints;
  final void Function(MaskKind kind, List<Offset> points) onCreate;
  final ValueChanged<String> onSelect;

  const PcMaskOverlay({
    super.key,
    required this.selected,
    required this.masks,
    required this.drawKind,
    required this.brushRadius,
    required this.onUpdatePoints,
    required this.onCreate,
    required this.onSelect,
  });

  @override
  State<PcMaskOverlay> createState() => _PcMaskOverlayState();
}

class _PcMaskOverlayState extends State<PcMaskOverlay> {
  Size _size = Size.zero;
  List<Offset>? _draft; // points being drawn or dragged
  double _brushSize = 0.06;
  Offset? _hover;

  // Drag state for editing the selected mask.
  int _handle = -1; // 0/1 endpoint, 2 = translate whole mask
  String? _dragId;
  Offset _dragStart = Offset.zero;
  List<Offset> _dragStartPoints = const [];

  Offset _norm(Offset local) => Offset(
        (local.dx / _size.width).clamp(0.0, 1.0).toDouble(),
        (local.dy / _size.height).clamp(0.0, 1.0).toDouble(),
      );

  Offset _px(Offset n) => Offset(n.dx * _size.width, n.dy * _size.height);

  Offset _anchor(MaskLayer m) {
    if (m.points.isEmpty) return const Offset(0.5, 0.5);
    if (m.kind == MaskKind.linear && m.points.length >= 2) {
      return Offset((m.points[0].dx + m.points[1].dx) / 2, (m.points[0].dy + m.points[1].dy) / 2);
    }
    if (m.kind == MaskKind.brush) {
      return m.points[m.points.length ~/ 2];
    }
    return m.points.first;
  }

  double _distToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 < 1e-6) return (p - a).distance;
    var t = ((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2;
    t = t.clamp(0.0, 1.0).toDouble();
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  void _onDown(PointerDownEvent e) {
    if (_size.isEmpty) return;
    final local = e.localPosition;
    final n = _norm(local);
    final kind = widget.drawKind;
    if (kind != null) {
      if (kind == MaskKind.brush) {
        _brushSize = widget.brushRadius.clamp(0.005, 0.6);
        setState(() => _draft = [n]);
      } else {
        setState(() => _draft = [n, n]);
      }
      return;
    }
    final sel = widget.selected;
    if (sel == null || !sel.hasShape) return;
    const hit = 17.0;
    final pts = sel.points.map(_px).toList();
    if (sel.kind == MaskKind.linear) {
      final d0 = (local - pts[0]).distance;
      final d1 = (local - pts[1]).distance;
      if (d0 <= hit || d1 <= hit) {
        _beginDrag(sel, d0 <= d1 ? 0 : 1, n);
        return;
      }
      if (pts.length >= 2 && _distToSegment(local, pts[0], pts[1]) <= 12) {
        _beginDrag(sel, 2, n);
        return;
      }
    } else if (sel.kind == MaskKind.radial) {
      final c = pts[0];
      final edge = pts[1];
      final r = (edge - c).distance;
      final dc = (local - c).distance;
      if ((local - edge).distance <= hit || (r > 8 && (dc - r).abs() <= 11)) {
        _beginDrag(sel, 1, n);
        return;
      }
      if (dc <= math.max(r, 10) || dc <= hit) {
        if (pts.length >= 2) {
          final len = (edge - c).distance;
          if (len > 1e-3) {
            // Translation, not scaling: pin 1 moves with the centre.
            _beginDrag(sel, 2, n);
            return;
          }
        }
        _beginDrag(sel, 0, n);
        return;
      }
    }
    // Tapping a numbered pin of another mask selects it.
    for (final m in widget.masks) {
      if (m.id == sel.id) continue;
      if ((_px(_anchor(m)) - local).distance <= 13) {
        widget.onSelect(m.id);
        return;
      }
    }
  }

  void _beginDrag(MaskLayer sel, int handle, Offset n) {
    _handle = handle;
    _dragId = sel.id;
    _dragStart = n;
    _dragStartPoints = List<Offset>.from(sel.points);
    setState(() => _draft = List<Offset>.from(sel.points));
  }

  List<Offset> _translate(Offset cur) {
    final d = cur - _dragStart;
    return [
      for (final p in _dragStartPoints)
        Offset((p.dx + d.dx).clamp(0.0, 1.0).toDouble(), (p.dy + d.dy).clamp(0.0, 1.0).toDouble()),
    ];
  }

  void _onMove(PointerMoveEvent e) {
    if (_size.isEmpty) return;
    final local = e.localPosition;
    final n = _norm(local);
    final kind = widget.drawKind;
    final draft = _draft;
    if (kind != null && draft != null) {
      if (kind == MaskKind.brush) {
        final last = draft.last;
        final aspect = _size.width / _size.height;
        final dx = (n.dx - last.dx) * aspect, dy = n.dy - last.dy;
        if (math.sqrt(dx * dx + dy * dy) >= math.max(_brushSize * 0.3, 0.004)) {
          setState(() => _draft = [...draft, n]);
        }
      } else {
        setState(() => _draft = [draft[0], n]);
      }
      return;
    }
    if (_handle < 0) return;
    final sel = widget.selected;
    final startPts = _dragStartPoints;
    if (startPts.isEmpty) return;
    List<Offset> next;
    if (_handle == 2) {
      next = _translate(n);
    } else {
      next = List<Offset>.from(startPts);
      if (_handle == 0) {
        next[0] = n;
      } else if (next.length >= 2) {
        next[1] = n;
      } else {
        next.add(n);
      }
    }
    if (sel != null && sel.id == _dragId) {
      setState(() => _draft = next);
      widget.onUpdatePoints(next);
    }
  }

  void _onUp(PointerUpEvent e) {
    final kind = widget.drawKind;
    final draft = _draft;
    if (kind != null) {
      final points = draft == null ? const <Offset>[] : List<Offset>.from(draft);
      setState(() => _draft = null);
      if (points.isEmpty) return;
      if (kind == MaskKind.brush) {
        widget.onCreate(MaskKind.brush, points);
        return;
      }
      if (points.length < 2) return;
      final span = (points[1] - points[0]);
      final aspect = _size.height <= 0 ? 1.0 : _size.width / _size.height;
      final pxSpan = math.sqrt(span.dx * aspect * span.dx * aspect + span.dy * span.dy) * _size.height;
      if (pxSpan >= 14) widget.onCreate(kind, [points[0], points[1]]);
      return;
    }
    if (_handle >= 0) {
      final next = _draft;
      final sel = widget.selected;
      if (next != null && sel != null && sel.id == _dragId) {
        widget.onUpdatePoints(next);
      }
    }
    _handle = -1;
    _dragId = null;
    _dragStartPoints = const [];
    if (_draft != null) setState(() => _draft = null);
  }

  void _onCancel(PointerCancelEvent e) {
    _handle = -1;
    _dragId = null;
    _dragStartPoints = const [];
    if (_draft != null) setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) {
    final armed = widget.drawKind != null;
    return LayoutBuilder(builder: (context, c) {
      _size = Size(c.maxWidth, c.maxHeight);
      final sel = widget.selected;
      final activeSel = (sel != null && (sel.hasShape || _draft != null)) ? sel : null;
      final enabled = armed || activeSel != null;
      return MouseRegion(
        cursor: armed ? SystemMouseCursors.precise : (activeSel != null ? SystemMouseCursors.grab : SystemMouseCursors.basic),
        onHover: (e) {
          if (armed && widget.drawKind == MaskKind.brush) {
            setState(() => _hover = e.localPosition);
          } else if (_hover != null) {
            setState(() => _hover = null);
          }
        },
        onExit: (_) {
          if (_hover != null) setState(() => _hover = null);
        },
        child: Listener(
          key: const ValueKey<String>('pc-mask-overlay'),
          behavior: enabled ? HitTestBehavior.opaque : HitTestBehavior.translucent,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: CustomPaint(
            size: Size.infinite,
            painter: _MaskOverlayPainter(
              masks: widget.masks,
              selected: sel,
              draft: _draft,
              drawKind: widget.drawKind,
              hover: _hover,
              brushRadius: widget.drawKind == MaskKind.brush ? widget.brushRadius : _brushSize,
              anchorOf: _anchor,
            ),
          ),
        ),
      );
    });
  }
}

class _MaskOverlayPainter extends CustomPainter {
  final List<MaskLayer> masks;
  final MaskLayer? selected;
  final List<Offset>? draft;
  final MaskKind? drawKind;
  final Offset? hover;
  final double brushRadius;
  final Offset Function(MaskLayer) anchorOf;

  _MaskOverlayPainter({
    required this.masks,
    required this.selected,
    required this.draft,
    required this.drawKind,
    required this.hover,
    required this.brushRadius,
    required this.anchorOf,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sel = selected;
    final editing = draft != null && draft!.isNotEmpty;
    final kind = drawKind;
    if (editing && kind != null) {
      // Live placement preview of the mask that is being drawn.
      if (kind == MaskKind.brush) {
        _paintBrush(canvas, size, draft!, brushRadius, false, 1.0);
      } else if (kind == MaskKind.linear) {
        _paintLinear(canvas, size, draft!, false, 1.0);
      } else {
        _paintRadial(canvas, size, draft!, false, 50, 1.0);
      }
    } else if (sel != null) {
      final pts = (editing && draft!.length == sel.points.length) ? draft! : sel.points;
      if (pts.isNotEmpty) {
        final op = sel.opacity.clamp(0.0, 100.0) / 100.0;
        canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(255, 255, 255, sel.enabled ? 1 : 0.45));
        if (sel.kind == MaskKind.brush) {
          _paintBrush(canvas, size, pts, sel.radius, sel.inverted, op);
        } else if (sel.kind == MaskKind.linear) {
          _paintLinear(canvas, size, pts, sel.inverted, op);
        } else {
          _paintRadial(canvas, size, pts, sel.inverted, sel.feather, op);
        }
        canvas.restore();
      }
    }

    // Numbered pins of the other masks so they can be picked on the canvas.
    for (var i = 0; i < masks.length; i++) {
      final m = masks[i];
      if (m.id == sel?.id) continue;
      final pos = Offset(anchorOf(m).dx * size.width, anchorOf(m).dy * size.height);
      _pin(canvas, pos, '${i + 1}', dim: !m.enabled);
    }

    // Brush cursor ring while the brush tool is armed.
    if (drawKind == MaskKind.brush && hover != null && (draft == null || draft!.isEmpty)) {
      final r = math.max(2.0, brushRadius * size.height);
      canvas.drawCircle(hover!, r, Paint()..color = PcColors.accentHi.withValues(alpha: 0.08));
      canvas.drawCircle(
        hover!,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = PcColors.accentHi.withValues(alpha: 0.9),
      );
      canvas.drawCircle(hover!, 1.8, Paint()..color = PcColors.accentHi);
    }
  }

  void _handle(Canvas canvas, Offset pos, {required bool filled, double size = 5.5}) {
    canvas.drawCircle(pos + const Offset(0, 1), size + 4, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(pos, size + 2.5, Paint()..color = filled ? PcColors.accentHi : PcColors.panel);
    canvas.drawCircle(
      pos,
      size + 2.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = PcColors.accentHi,
    );
    if (filled) canvas.drawCircle(pos, size * 0.42, Paint()..color = PcColors.accentInk);
  }

  void _pin(Canvas canvas, Offset pos, String label, {bool dim = false}) {
    final fg = dim ? PcColors.muted : PcColors.accentHi;
    canvas.drawCircle(pos + const Offset(0, 1), 12, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(pos, 10.5, Paint()..color = PcColors.panel.withValues(alpha: 0.94));
    canvas.drawCircle(
      pos,
      10.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = fg.withValues(alpha: dim ? 0.55 : 0.9),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: fg, height: 1.0),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
  }

  void _paintLinear(Canvas canvas, Size size, List<Offset> pts, bool inverted, double opacity01) {
    if (pts.isEmpty) return;
    final rect = Offset.zero & size;
    final hi = PcColors.accentHi;
    final a = Offset(pts[0].dx * size.width, pts[0].dy * size.height);
    final b = pts.length >= 2 ? Offset(pts[1].dx * size.width, pts[1].dy * size.height) : a;
    final strong = hi.withValues(alpha: 0.22 * opacity01);
    final clear = hi.withValues(alpha: 0.0);
    if (pts.length >= 2 && (b - a).distance >= 1) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(a, b, inverted ? [strong, clear] : [clear, strong], const [0.0, 1.0]),
      );
      final dir = b - a;
      final len = dir.distance;
      final n = Offset(-dir.dy / len, dir.dx / len);
      final ext = size.longestSide;
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = hi.withValues(alpha: 0.30);
      canvas.drawLine(a - n * ext, a + n * ext, line);
      canvas.drawLine(b - n * ext, b + n * ext, line..color = hi.withValues(alpha: 0.7));
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = 1.4
          ..color = hi.withValues(alpha: 0.88),
      );
    }
    _handle(canvas, a, filled: false);
    if ((b - a).distance >= 1) _handle(canvas, b, filled: true);
  }

  void _paintRadial(Canvas canvas, Size size, List<Offset> pts, bool inverted, double feather, double opacity01) {
    if (pts.isEmpty) return;
    final hi = PcColors.accentHi;
    final rect = Offset.zero & size;
    final c = Offset(pts[0].dx * size.width, pts[0].dy * size.height);
    final e = pts.length >= 2 ? Offset(pts[1].dx * size.width, pts[1].dy * size.height) : c;
    final r = (e - c).distance;
    final inner = (1 - feather.clamp(0.0, 100.0) / 100.0).clamp(0.0, 0.98).toDouble();
    if (r >= 2) {
      final strong = hi.withValues(alpha: 0.22 * opacity01);
      final clear = hi.withValues(alpha: 0.0);
      if (inverted) {
        canvas.saveLayer(rect, Paint());
        canvas.drawRect(rect, Paint()..color = hi.withValues(alpha: 0.16 * opacity01));
        final erase = ui.Gradient.radial(
          c,
          r,
          const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
          [0.0, inner == 0 ? 0.001 : inner, 1.0],
        );
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = erase
            ..blendMode = BlendMode.dstOut,
        );
        canvas.restore();
      } else {
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = ui.Gradient.radial(c, r, [strong, strong, clear], [0.0, inner == 0 ? 0.001 : inner, 1.0]),
        );
      }
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = hi.withValues(alpha: 0.78 * opacity01 + 0.1),
      );
    }
    final guide = Paint()
      ..strokeWidth = 1
      ..color = hi.withValues(alpha: 0.35);
    canvas.drawLine(Offset(c.dx - 11, c.dy), Offset(c.dx + 11, c.dy), guide);
    canvas.drawLine(Offset(c.dx, c.dy - 11), Offset(c.dx, c.dy + 11), guide);
    _handle(canvas, c, filled: true);
    if (r >= 2) _handle(canvas, e, filled: false);
  }

  void _paintBrush(Canvas canvas, Size size, List<Offset> pts, double radiusFrac, bool inverted, double opacity01) {
    if (pts.isEmpty) return;
    final hi = PcColors.accentHi;
    final r = math.max(1.5, radiusFrac.clamp(0.005, 0.6) * size.height);
    final rect = Offset.zero & size;
    final stamps = _stamps(pts, radiusFrac.clamp(0.005, 0.6), size.width / size.height);
    if (inverted) {
      canvas.saveLayer(rect, Paint());
      canvas.drawRect(rect, Paint()..color = hi.withValues(alpha: 0.13 * opacity01));
      for (final s in stamps) {
        canvas.drawCircle(
          Offset(s.dx * size.width, s.dy * size.height),
          r * 0.86,
          Paint()
            ..color = Colors.white
            ..blendMode = BlendMode.dstOut,
        );
      }
      canvas.restore();
    } else {
      final fill = Paint()..color = hi.withValues(alpha: 0.17 * opacity01);
      for (final s in stamps) {
        canvas.drawCircle(Offset(s.dx * size.width, s.dy * size.height), r * 0.86, fill);
      }
    }
    final first = Offset(pts.first.dx * size.width, pts.first.dy * size.height);
    _handle(canvas, first, filled: true, size: 4.5);
  }

  List<Offset> _stamps(List<Offset> pts, double radius, double aspect) {
    final spacing = math.max(radius * 0.4, 0.002);
    final out = <Offset>[pts.first];
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final dx = (b.dx - a.dx) * aspect, dy = b.dy - a.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final n = math.max(1, (dist / spacing).ceil());
      for (var k = 1; k <= n; k++) {
        final t = k / n;
        out.add(Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t));
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant _MaskOverlayPainter old) =>
      old.masks != masks ||
      old.selected != selected ||
      old.draft != draft ||
      old.drawKind != drawKind ||
      old.hover != hover ||
      old.brushRadius != brushRadius;
}
