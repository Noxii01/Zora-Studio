import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class FovTool extends StatefulWidget {
  const FovTool({super.key});
  @override
  State<FovTool> createState() => _FovToolState();
}

class _FovToolState extends State<FovTool> {
  double _focal = 24;
  int _sensorIdx = 0;
  bool _portrait = false;
  double _distance = 20;
  double _focalB = 85;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    final r = computeFov(_focal, sensor, portrait: _portrait);
    final r2 = computeFov(_focalB, sensor, portrait: _portrait);
    return ToolScaffold(
      title: 'Field of View',
      subtitle: 'Horizontal · vertical · diagonal angle & scene coverage',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Lens & framing',
            icon: Icons.crop_free_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                Row(
                  children: [
                    Expanded(
                      child: SegPills<bool>(
                        options: const [false, true],
                        selected: _portrait,
                        labelOf: (v) => v ? 'Portrait' : 'Landscape',
                        accent: AppColors.cyan,
                        onSelected: (v) => setState(() => _portrait = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ParamSlider(
                  label: 'Focal length',
                  value: _focal,
                  min: 8,
                  max: 400,
                  divisions: 196,
                  valueText: '${_focal.round()} mm',
                  onChanged: (v) => setState(() => _focal = v),
                ),
                ParamSlider(
                  label: 'Subject distance',
                  value: _distance,
                  min: 0.5,
                  max: 200,
                  divisions: 199,
                  valueText: '${_distance.toStringAsFixed(_distance < 10 ? 1 : 0)} m',
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _distance = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Angle of view · ${_focal.round()} mm on ${sensor.name}',
            icon: Icons.landscape_outlined,
            accent: AppColors.cyan,
            child: Column(
              children: [
                FovDiagram(fov: r),
                const SizedBox(height: 10),
                StatGrid(children: [
                  StatTile(label: 'Horizontal FOV', value: '${r.horizontalDeg.toStringAsFixed(1)}°', accent: AppColors.cyan, sub: '${_portrait ? sensor.heightMm : sensor.widthMm} mm sensor side'),
                  StatTile(label: 'Vertical FOV', value: '${r.verticalDeg.toStringAsFixed(1)}°', accent: AppColors.cyan, sub: '${_portrait ? sensor.widthMm : sensor.heightMm} mm sensor side'),
                  StatTile(label: 'Diagonal FOV', value: '${r.diagonalDeg.toStringAsFixed(1)}°', accent: AppColors.violet, sub: 'corner to corner'),
                  StatTile(label: '35 mm equivalent', value: '${(_focal * sensor.crop).round()} mm', accent: AppColors.amber, sub: 'crop factor ${sensor.crop}×'),
                  StatTile(label: 'Scene width @ ${_distance.toStringAsFixed(1)} m', value: '${r.sceneWidthM(_distance).toStringAsFixed(r.sceneWidthM(_distance) < 10 ? 2 : 1)} m', accent: AppColors.green, sub: 'fills frame horizontally'),
                  StatTile(label: 'Scene height @ ${_distance.toStringAsFixed(1)} m', value: '${r.sceneHeightM(_distance).toStringAsFixed(r.sceneHeightM(_distance) < 10 ? 2 : 1)} m', accent: AppColors.green, sub: 'fills frame vertically'),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Compare another focal length',
            icon: Icons.compare_arrows_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ParamSlider(
                  label: 'Second focal length',
                  value: _focalB,
                  min: 8,
                  max: 400,
                  divisions: 196,
                  valueText: '${_focalB.round()} mm',
                  accent: AppColors.violet,
                  onChanged: (v) => setState(() => _focalB = v),
                ),
                StatGrid(children: [
                  StatTile(label: '${_focalB.round()} mm covers', value: '${r2.sceneWidthM(_distance).toStringAsFixed(1)} × ${r2.sceneHeightM(_distance).toStringAsFixed(1)} m', sub: 'at ${_distance.toStringAsFixed(1)} m', accent: AppColors.violet),
                  StatTile(
                    label: 'Telephoto compression',
                    value: '${(r2.horizontalDeg / r.horizontalDeg).toStringAsFixed(2)}× narrower',
                    sub: 'vs ${_focal.round()} mm',
                    accent: AppColors.pink,
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Simple cone diagram showing the angle of view.
class FovDiagram extends StatelessWidget {
  final FovResult fov;
  const FovDiagram({super.key, required this.fov});
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 140,
      decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(12)),
      child: CustomPaint(painter: _FovPainter(fov.horizontalDeg), child: const SizedBox.expand()),
    );
  }
}

class _FovPainter extends CustomPainter {
  final double angleDeg;
  _FovPainter(this.angleDeg);

  @override
  void paint(Canvas canvas, Size size) {
    final cam = Offset(24, size.height / 2);
    final half = angleDeg * math.pi / 360;
    const len = 1.0;
    final right = Offset(cam.dx + math.cos(half) * (size.width - 46), cam.dy - math.sin(half) * (size.width - 46) * 0.5);
    final rightLow = Offset(cam.dx + math.cos(half) * (size.width - 46), cam.dy + math.sin(half) * (size.width - 46) * 0.5);
    final cone = Path()
      ..moveTo(cam.dx, cam.dy)
      ..lineTo(right.dx, right.dy)
      ..lineTo(rightLow.dx, rightLow.dy)
      ..close();
    canvas.drawPath(cone, Paint()..color = AppColors.cyan.withValues(alpha: 0.12));
    final line = Paint()
      ..color = AppColors.cyan.withValues(alpha: 0.75)
      ..strokeWidth = 1.5;
    canvas.drawLine(cam, right, line);
    canvas.drawLine(cam, rightLow, line);
    canvas.drawCircle(cam, 7, Paint()..color = AppColors.amber);
    canvas.drawCircle(cam, 3, Paint()..color = AppColors.bg);
    // scene plane
    canvas.drawLine(right, rightLow, Paint()..color = AppColors.green..strokeWidth = 2.5);
    final tp = TextPainter(
      text: TextSpan(text: '${angleDeg.toStringAsFixed(1)}°', style: const TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(36, size.height / 2 - tp.height / 2));
    final tp2 = TextPainter(
      text: const TextSpan(text: 'scene plane', style: TextStyle(color: AppColors.muted, fontSize: 9.5)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp2.paint(canvas, Offset(size.width - tp2.width - 4, size.height - 16));
    // clamp unused variable removal
    assert(len > 0);
  }

  @override
  bool shouldRepaint(covariant _FovPainter oldDelegate) => oldDelegate.angleDeg != angleDeg;
}
