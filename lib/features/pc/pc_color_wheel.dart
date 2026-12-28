import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pc_theme.dart';

/// A Lightroom-style colour wheel. Hue is the angle around the wheel
/// (red at 3 o'clock, then yellow, green, cyan, blue, magenta) and saturation
/// is the distance from the centre. Dragging on the wheel reports both.
class PcColorWheel extends StatelessWidget {
  final double hue; // 0..360
  final double saturation; // 0..100
  final double size;
  final bool selected;
  final ValueChanged<({double hue, double sat})>? onChanged;

  const PcColorWheel({
    super.key,
    required this.hue,
    required this.saturation,
    this.size = 64,
    this.selected = false,
    this.onChanged,
  });

  void _handle(Offset local, double side) {
    if (onChanged == null) return;
    final radius = side / 2 - 3;
    if (radius <= 0) return;
    final dx = local.dx - side / 2;
    final dy = local.dy - side / 2;
    var deg = math.atan2(dy, dx) * 180 / math.pi;
    if (deg < 0) deg += 360;
    final sat = (math.sqrt(dx * dx + dy * dy) / radius * 100).clamp(0.0, 100.0).toDouble();
    onChanged!((hue: deg, sat: sat));
  }

  @override
  Widget build(BuildContext context) {
    final r = (size / 2 - 3).clamp(1.0, 400.0).toDouble();
    final side = r * 2 + 6;
    final angle = hue * math.pi / 180;
    final handle = Offset(
      side / 2 + math.cos(angle) * r * (saturation.clamp(0.0, 100.0) / 100),
      side / 2 + math.sin(angle) * r * (saturation.clamp(0.0, 100.0) / 100),
    );
    return MouseRegion(
      cursor: onChanged == null ? SystemMouseCursors.basic : SystemMouseCursors.precise,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _handle(e.localPosition, side),
        onPointerMove: (e) => _handle(e.localPosition, side),
        child: CustomPaint(
          size: Size(side, side),
          painter: _PcColorWheelPainter(
            hue: hue,
            handle: handle,
            radius: r,
            selected: selected,
            interactive: onChanged != null,
          ),
        ),
      ),
    );
  }
}

class _PcColorWheelPainter extends CustomPainter {
  final double hue;
  final Offset handle;
  final double radius;
  final bool selected;
  final bool interactive;

  const _PcColorWheelPainter({
    required this.hue,
    required this.handle,
    required this.radius,
    required this.selected,
    required this.interactive,
  });

  static const List<Color> _hues = [
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = SweepGradient(colors: _hues).createShader(rect),
    );
    // Desaturate towards the white centre, like Lightroom's colour wheels.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.93),
            Colors.white.withValues(alpha: 0.55),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.34, 0.72],
        ).createShader(rect),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 1.6 : 1.0
        ..color = selected ? PcColors.accent : Colors.white.withValues(alpha: 0.22),
    );
    if (!selected && interactive) {
      canvas.drawCircle(center, radius + 2.5, Paint()..color = Colors.white.withValues(alpha: 0.05));
    }
    // Handle: a small ring with the selected hue inside.
    final hsv = HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor();
    canvas.drawCircle(handle, 5.6, Paint()..color = Colors.black.withValues(alpha: 0.55));
    canvas.drawCircle(handle, 4.2, Paint()..color = hsv);
    canvas.drawCircle(
      handle,
      4.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = Colors.white.withValues(alpha: 0.95),
    );
  }

  @override
  bool shouldRepaint(covariant _PcColorWheelPainter old) =>
      old.hue != hue || old.handle != handle || old.radius != radius || old.selected != selected || old.interactive != interactive;
}
