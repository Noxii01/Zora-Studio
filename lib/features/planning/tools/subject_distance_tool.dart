import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class SubjectDistanceTool extends StatefulWidget {
  const SubjectDistanceTool({super.key});
  @override
  State<SubjectDistanceTool> createState() => _SubjectDistanceToolState();
}

class _SubjectDistanceToolState extends State<SubjectDistanceTool> {
  double _height = 1.75;
  double _width = 0.6;
  double _focal = 50;
  int _sensorIdx = 0;
  bool _portrait = false;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    final r = subjectDistance(
      realHeightM: _height,
      realWidthM: _width,
      focalMm: _focal,
      sensor: sensor,
      portrait: _portrait,
    );
    final recommended = r.byHeightM > r.byWidthM ? r.byHeightM : r.byWidthM;
    return ToolScaffold(
      title: 'Subject Distance',
      subtitle: 'How far to stand so the subject fills the frame',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Subject & lens',
            icon: Icons.accessibility_new_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ParamSlider(
                  label: 'Subject height',
                  value: _height,
                  min: 0.2,
                  max: 12,
                  divisions: 118,
                  valueText: '${_height.toStringAsFixed(2)} m',
                  icon: Icons.height_rounded,
                  onChanged: (v) => setState(() => _height = v),
                ),
                ParamSlider(
                  label: 'Subject width',
                  value: _width,
                  min: 0.1,
                  max: 12,
                  divisions: 119,
                  valueText: '${_width.toStringAsFixed(2)} m',
                  icon: Icons.swap_horiz_rounded,
                  onChanged: (v) => setState(() => _width = v),
                ),
                ParamSlider(
                  label: 'Focal length',
                  value: _focal,
                  min: 8,
                  max: 400,
                  divisions: 196,
                  valueText: '${_focal.round()} mm',
                  onChanged: (v) => setState(() => _focal = v),
                ),
                const SizedBox(height: 4),
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                SegPills<bool>(
                  options: const [false, true],
                  selected: _portrait,
                  labelOf: (v) => v ? 'Portrait orientation' : 'Landscape orientation',
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _portrait = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Stand here',
            icon: Icons.social_distance_rounded,
            accent: AppColors.cyan,
            child: Column(
              children: [
                _DistanceDiagram(distanceM: recommended),
                const SizedBox(height: 12),
                StatGrid(children: [
                  StatTile(
                    label: 'Recommended distance',
                    value: '${recommended.toStringAsFixed(2)} m',
                    sub: '${mToFeet(recommended).toStringAsFixed(1)} ft · subject fills frame',
                    accent: AppColors.cyan,
                    icon: Icons.flag_rounded,
                  ),
                  StatTile(
                    label: 'Fit by height',
                    value: '${r.byHeightM.toStringAsFixed(2)} m',
                    sub: '${mToFeet(r.byHeightM).toStringAsFixed(1)} ft · height matches sensor side',
                    accent: AppColors.amber,
                  ),
                  StatTile(
                    label: 'Fit by width',
                    value: '${r.byWidthM.toStringAsFixed(2)} m',
                    sub: '${mToFeet(r.byWidthM).toStringAsFixed(1)} ft · width matches sensor side',
                    accent: AppColors.amber,
                  ),
                  StatTile(
                    label: 'Framing at that distance',
                    value: '${computeFov(_focal, sensor, portrait: _portrait).sceneWidthM(recommended).toStringAsFixed(2)} × ${computeFov(_focal, sensor, portrait: _portrait).sceneHeightM(recommended).toStringAsFixed(2)} m',
                    sub: 'full frame coverage',
                    accent: AppColors.green,
                  ),
                ]),
                const SizedBox(height: 10),
                const InfoBanner(
                  'Distance = real size × focal length ÷ sensor dimension. On iPhone/Android the Day AR & Night AR tools overlay horizon bearings, and the step counter trick (≈0.75 m per step) helps confirm your distance on location.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DistanceDiagram extends StatelessWidget {
  final double distanceM;
  const _DistanceDiagram({required this.distanceM});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 118,
      decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(12)),
      child: CustomPaint(painter: _DistancePainter(distanceM), child: const SizedBox.expand()),
    );
  }
}

class _DistancePainter extends CustomPainter {
  final double distanceM;
  _DistancePainter(this.distanceM);

  @override
  void paint(Canvas canvas, Size size) {
    final ground = size.height - 24.0;
    final cam = Offset(26, ground);
    final subjX = size.width - 46;
    // camera
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cam.dx, ground - 14), width: 30, height: 22), const Radius.circular(5)),
      Paint()..color = AppColors.amber,
    );
    canvas.drawCircle(Offset(cam.dx + 6, ground - 14), 6, Paint()..color = AppColors.bg);
    // cone to subject
    final topY = 14.0;
    final bottomY = ground;
    final cone = Path()
      ..moveTo(cam.dx, ground - 14)
      ..lineTo(subjX, topY)
      ..lineTo(subjX, bottomY)
      ..close();
    canvas.drawPath(cone, Paint()..color = AppColors.cyan.withValues(alpha: 0.10));
    // subject (person silhouette)
    final p = Paint()..color = AppColors.cyan;
    final h = bottomY - topY;
    canvas.drawCircle(Offset(subjX, topY + h * 0.14), h * 0.11, p);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(subjX - h * 0.13, topY + h * 0.26, h * 0.26, h * 0.74), const Radius.circular(8)),
      p,
    );
    // ground line
    canvas.drawLine(Offset(8, ground), Offset(size.width - 8, ground), Paint()..color = const Color(0xFF2B3340)..strokeWidth = 1.5);
    // distance label
    final tp = TextPainter(
      text: TextSpan(
        text: distanceM >= 100 ? '${distanceM.toStringAsFixed(0)} m' : '${distanceM.toStringAsFixed(1)} m',
        style: const TextStyle(color: AppColors.text, fontSize: 15, fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((cam.dx + subjX) / 2 - tp.width / 2, ground + 3));
  }

  @override
  bool shouldRepaint(covariant _DistancePainter oldDelegate) => oldDelegate.distanceM != distanceM;
}
