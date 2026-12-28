import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'pc_theme.dart';

/// Interactive non-destructive crop overlay drawn on top of the full oriented
/// photo. Drag inside to move the frame, drag a corner or edge to resize it.
/// All values are normalized (0..1) within the image canvas; [lockAspect] is
/// the desired output pixel aspect ratio (w / h) or null for a free crop.
///
/// While zoomed in crop mode, [onPanCanvas] receives drag deltas (in overlay
/// pixels) for moves that do not belong to the crop frame: primary drags
/// outside the frame (or anywhere while the frame covers the whole photo),
/// plus middle/right-button drags anywhere.
class PcCropOverlay extends StatefulWidget {
  final Rect crop;
  final double imageAspect;
  final double? lockAspect;
  final ValueChanged<Rect> onChanged;
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;
  final ValueChanged<Offset>? onPanCanvas;
  final bool canPan;

  const PcCropOverlay({
    super.key,
    required this.crop,
    required this.imageAspect,
    required this.lockAspect,
    required this.onChanged,
    this.onDragStart,
    this.onDragEnd,
    this.onPanCanvas,
    this.canPan = false,
  });

  @override
  State<PcCropOverlay> createState() => _PcCropOverlayState();
}

enum _CropDrag { move, tl, tr, bl, br, t, b, l, r }

class _PcCropOverlayState extends State<PcCropOverlay> {
  _CropDrag? _drag;
  Rect _startRect = const Rect.fromLTWH(0, 0, 1, 1);
  Offset _startPos = Offset.zero;
  Size _startSize = Size.zero;
  bool _panning = false;
  Offset _lastPan = Offset.zero;
  Offset? _rawDown;
  int? _panPointer;
  Offset _panPointerLast = Offset.zero;
  static const double _minSize = 0.06;

  double get _lockNorm {
    final lock = widget.lockAspect;
    if (lock == null || lock <= 0 || widget.imageAspect <= 0) return 0;
    return lock / widget.imageAspect; // normalized cropW / cropH
  }

  _CropDrag? _hit(Offset local, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return null;
    final r = Rect.fromLTRB(
      widget.crop.left * w,
      widget.crop.top * h,
      widget.crop.right * w,
      widget.crop.bottom * h,
    );
    const corner = 22.0;
    const edge = 12.0;
    final p = local;
    if ((p - r.topLeft).distance <= corner) return _CropDrag.tl;
    if ((p - r.topRight).distance <= corner) return _CropDrag.tr;
    if ((p - r.bottomLeft).distance <= corner) return _CropDrag.bl;
    if ((p - r.bottomRight).distance <= corner) return _CropDrag.br;
    if (p.dx >= r.left - edge && p.dx <= r.right + edge) {
      if ((p.dy - r.top).abs() <= edge) return _CropDrag.t;
      if ((p.dy - r.bottom).abs() <= edge) return _CropDrag.b;
    }
    if (p.dy >= r.top - edge && p.dy <= r.bottom + edge) {
      if ((p.dx - r.left).abs() <= edge) return _CropDrag.l;
      if ((p.dx - r.right).abs() <= edge) return _CropDrag.r;
    }
    if (r.contains(p)) return _CropDrag.move;
    return null;
  }

  void _onStart(DragStartDetails d, Size size) {
    var hit = _hit(d.localPosition, size);
    // A full-frame crop has nothing to move or resize inside the frame, so a
    // primary drag there pans the zoomed photo instead.
    final fullFrame = widget.crop.width >= 0.999 && widget.crop.height >= 0.999;
    if (hit == _CropDrag.move && fullFrame && widget.onPanCanvas != null) hit = null;
    _startSize = size;
    _startPos = d.localPosition;
    _lastPan = d.localPosition;
    _startRect = widget.crop;
    final pan = hit == null && widget.onPanCanvas != null;
    if (pan) {
      // Include the movement that happened before the drag recogniser fired
      // (touch slop) so panning tracks the pointer from the very first pixel.
      final raw = _rawDown;
      final lead = raw == null ? Offset.zero : d.localPosition - raw;
      if (lead != Offset.zero) widget.onPanCanvas?.call(lead);
    }
    _rawDown = null;
    setState(() {
      _drag = hit;
      _panning = pan;
    });
    if (hit != null || pan) widget.onDragStart?.call();
  }

  void _onUpdate(DragUpdateDetails d, Size size) {
    if (_panning) {
      final delta = d.localPosition - _lastPan;
      _lastPan = d.localPosition;
      if (delta != Offset.zero) widget.onPanCanvas?.call(delta);
      return;
    }
    final mode = _drag;
    if (mode == null || size.isEmpty || _startSize.isEmpty) return;
    final dx = (d.localPosition.dx - _startPos.dx) / _startSize.width;
    final dy = (d.localPosition.dy - _startPos.dy) / _startSize.height;
    final next = _resize(_startRect, mode, dx, dy);
    widget.onChanged(next);
  }

  void _onEnd() {
    if (_drag == null && !_panning) return;
    if (_panning) {
      setState(() => _panning = false);
    } else {
      _drag = null;
    }
    widget.onDragEnd?.call();
  }

  void _panPointerDown(PointerDownEvent e) {
    _rawDown = e.localPosition;
    if (widget.onPanCanvas == null) return;
    if (e.buttons & (kMiddleMouseButton | kSecondaryMouseButton) == 0) return;
    _panPointer = e.pointer;
    _panPointerLast = e.localPosition;
    setState(() {});
  }

  void _panPointerMove(PointerMoveEvent e) {
    if (_panPointer != e.pointer) return;
    final delta = e.localPosition - _panPointerLast;
    _panPointerLast = e.localPosition;
    if (delta != Offset.zero) widget.onPanCanvas?.call(delta);
  }

  void _panPointerEnd(PointerEvent e) {
    _rawDown = null;
    if (_panPointer != e.pointer) return;
    _panPointer = null;
    setState(() {});
  }

  Rect _resize(Rect s, _CropDrag mode, double dx, double dy) {
    final k = _lockNorm;
    if (mode == _CropDrag.move) {
      final left = (s.left + dx).clamp(0.0, 1.0 - s.width).toDouble();
      final top = (s.top + dy).clamp(0.0, 1.0 - s.height).toDouble();
      return Rect.fromLTWH(left, top, s.width, s.height);
    }

    final leftHandle = mode == _CropDrag.tl || mode == _CropDrag.bl || mode == _CropDrag.l;
    final rightHandle = mode == _CropDrag.tr || mode == _CropDrag.br || mode == _CropDrag.r;
    final topHandle = mode == _CropDrag.tl || mode == _CropDrag.tr || mode == _CropDrag.t;
    final bottomHandle = mode == _CropDrag.bl || mode == _CropDrag.br || mode == _CropDrag.b;

    // Corner resize: anchor the opposite corner.
    if ((leftHandle || rightHandle) && (topHandle || bottomHandle)) {
      final anchorX = leftHandle ? s.right : s.left;
      final anchorY = topHandle ? s.bottom : s.top;
      final grabX = leftHandle ? s.left : s.right;
      final grabY = topHandle ? s.top : s.bottom;
      final candW = leftHandle ? anchorX - (grabX + dx) : (grabX + dx) - anchorX;
      final candH = topHandle ? anchorY - (grabY + dy) : (grabY + dy) - anchorY;
      final maxW = leftHandle ? anchorX : 1.0 - anchorX;
      final maxH = topHandle ? anchorY : 1.0 - anchorY;
      double w, h;
      if (k > 0) {
        final relW = (candW - s.width).abs() / math.max(0.0001, s.width);
        final relH = (candH - s.height).abs() / math.max(0.0001, s.height);
        if (relW >= relH) {
          final maxAllowed = math.min(maxW, maxH * k);
          w = candW.clamp(_minSize, math.max(_minSize, maxAllowed)).toDouble();
          h = w / k;
        } else {
          final maxAllowed = math.min(maxH, maxW / k);
          h = candH.clamp(_minSize, math.max(_minSize, maxAllowed)).toDouble();
          w = h * k;
        }
        if (w > maxW) {
          w = maxW;
          h = w / k;
        }
        if (h > maxH) {
          h = maxH;
          w = h * k;
        }
      } else {
        w = candW.clamp(_minSize, math.max(_minSize, maxW)).toDouble();
        h = candH.clamp(_minSize, math.max(_minSize, maxH)).toDouble();
      }
      final left = leftHandle ? anchorX - w : anchorX;
      final top = topHandle ? anchorY - h : anchorY;
      return _clampRect(Rect.fromLTWH(left, top, w, h));
    }

    // Edge resize.
    if (leftHandle || rightHandle) {
      final anchorX = leftHandle ? s.right : s.left;
      final candW = leftHandle ? anchorX - (s.left + dx) : (s.right + dx) - anchorX;
      final maxW = leftHandle ? anchorX : 1.0 - anchorX;
      // On a locked aspect ratio an edge drag scales the perpendicular side
      // around the frame centre, just like Lightroom's crop frame.
      final maxLockedW = k > 0 ? k : maxW;
      var w = candW.clamp(_minSize, math.max(_minSize, math.min(maxW, maxLockedW))).toDouble();
      if (k > 0) {
        var h = w / k;
        if (h > 1.0) {
          h = 1.0;
          w = h * k;
        }
        final cy = s.center.dy.clamp(h / 2, 1.0 - h / 2).toDouble();
        final left = leftHandle ? anchorX - w : anchorX;
        final top = cy - h / 2;
        return _clampRect(Rect.fromLTWH(left, top, w, h));
      }
      final top = s.top;
      final left = leftHandle ? anchorX - w : anchorX;
      return _clampRect(Rect.fromLTWH(left, top, w, s.height));
    }

    // Top / bottom edge.
    final anchorY = topHandle ? s.bottom : s.top;
    final candH = topHandle ? anchorY - (s.top + dy) : (s.bottom + dy) - anchorY;
    final maxH = topHandle ? anchorY : 1.0 - anchorY;
    if (k > 0) {
      final maxHFromW = 1.0 / k;
      var h = candH.clamp(_minSize, math.max(_minSize, math.min(maxH, maxHFromW))).toDouble();
      var w = h * k;
      if (w > 1.0) {
        w = 1.0;
        h = w / k;
      }
      final cx = s.center.dx.clamp(w / 2, 1.0 - w / 2).toDouble();
      final left = cx - w / 2;
      final top = topHandle ? anchorY - h : anchorY;
      return _clampRect(Rect.fromLTWH(left, top, w, h));
    }
    final h = candH.clamp(_minSize, math.max(_minSize, maxH)).toDouble();
    final top = topHandle ? anchorY - h : anchorY;
    return _clampRect(Rect.fromLTWH(s.left, top, s.width, h));
  }

  Rect _clampRect(Rect r) {
    final w = r.width.clamp(_minSize, 1.0).toDouble();
    final h = r.height.clamp(_minSize, 1.0).toDouble();
    final left = r.left.clamp(0.0, 1.0 - w).toDouble();
    final top = r.top.clamp(0.0, 1.0 - h).toDouble();
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final panning = _panning || _panPointer != null;
        return Listener(
          onPointerDown: _panPointerDown,
          onPointerMove: _panPointerMove,
          onPointerUp: _panPointerEnd,
          onPointerCancel: _panPointerEnd,
          child: MouseRegion(
            cursor: panning
                ? SystemMouseCursors.grabbing
                : (widget.canPan ? SystemMouseCursors.grab : SystemMouseCursors.precise),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => _onStart(d, size),
              onPanUpdate: (d) => _onUpdate(d, size),
              onPanEnd: (_) => _onEnd(),
              onPanCancel: _onEnd,
              child: SizedBox.expand(
                child: CustomPaint(
                  painter: _CropPainter(
                    crop: widget.crop,
                    active: _drag != null || panning,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CropPainter extends CustomPainter {
  final Rect crop;
  final bool active;

  const _CropPainter({required this.crop, required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final r = Rect.fromLTRB(
      crop.left.clamp(0.0, 1.0) * size.width,
      crop.top.clamp(0.0, 1.0) * size.height,
      crop.right.clamp(0.0, 1.0) * size.width,
      crop.bottom.clamp(0.0, 1.0) * size.height,
    );
    final full = Offset.zero & size;
    final scrim = Paint()..color = Colors.black.withValues(alpha: 0.62);
    // Darken everything outside the crop frame.
    canvas.drawRect(Rect.fromLTRB(full.left, full.top, full.right, r.top), scrim);
    canvas.drawRect(Rect.fromLTRB(full.left, r.bottom, full.right, full.bottom), scrim);
    canvas.drawRect(Rect.fromLTRB(full.left, r.top, r.left, r.bottom), scrim);
    canvas.drawRect(Rect.fromLTRB(r.right, r.top, full.right, r.bottom), scrim);

    // Rule-of-thirds guide inside the crop.
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: active ? 0.42 : 0.30)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      final x = r.left + r.width * i / 3;
      final y = r.top + r.height * i / 3;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), grid);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), grid);
    }

    // Crop frame.
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0xFFEFC994);
    canvas.drawRect(r, border);

    // Corner L brackets.
    const len = 16.0;
    final corner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.square
      ..color = const Color(0xFFEFC994);
    void drawCorner(Offset at, double sx, double sy) {
      canvas.drawLine(at, at + Offset(len * sx, 0), corner);
      canvas.drawLine(at, at + Offset(0, len * sy), corner);
    }

    drawCorner(r.topLeft, 1, 1);
    drawCorner(r.topRight, -1, 1);
    drawCorner(r.bottomLeft, 1, -1);
    drawCorner(r.bottomRight, -1, -1);

    // Edge mid-point grips.
    final grip = Paint()..color = Colors.white;
    final gripEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = PcColors.accent;
    void dot(Offset p) {
      final rr = RRect.fromRectAndRadius(Rect.fromCenter(center: p, width: 7, height: 7), const Radius.circular(2));
      canvas.drawRRect(rr, grip);
      canvas.drawRRect(rr, gripEdge);
    }

    dot(Offset(r.center.dx, r.top));
    dot(Offset(r.center.dx, r.bottom));
    dot(Offset(r.left, r.center.dy));
    dot(Offset(r.right, r.center.dy));
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) => old.crop != crop || old.active != active;
}
