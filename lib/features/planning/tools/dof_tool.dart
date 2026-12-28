import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class DofTool extends StatefulWidget {
  const DofTool({super.key});
  @override
  State<DofTool> createState() => _DofToolState();
}

class _DofToolState extends State<DofTool> {
  double _focal = 50;
  double _aperture = 2.8;
  double _distance = 3;
  int _sensorIdx = 0;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    final r = computeDof(_focal, _aperture, _distance, sensor.cocMm);
    String m(double v) => v == double.infinity ? '∞' : '${v.toStringAsFixed(v < 10 ? 2 : 1)} m';
    return ToolScaffold(
      title: 'Depth of Field',
      subtitle: 'Near / far focus limits, hyperfocal & blur split',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Lens & subject',
            icon: Icons.camera_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                ParamSlider(
                  label: 'Focal length',
                  value: _focal,
                  min: 12,
                  max: 400,
                  divisions: 194,
                  valueText: '${_focal.round()} mm',
                  onChanged: (v) => setState(() => _focal = v),
                ),
                ParamSlider(
                  label: 'Aperture',
                  value: _aperture,
                  min: 1.2,
                  max: 22,
                  divisions: 52,
                  valueText: formatAperture(_aperture),
                  onChanged: (v) => setState(() => _aperture = v),
                ),
                ParamSlider(
                  label: 'Focus distance',
                  value: _distance,
                  min: 0.2,
                  max: 30,
                  divisions: 298,
                  valueText: '${_distance.toStringAsFixed(1)} m',
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _distance = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Depth of field',
            icon: Icons.center_focus_strong_rounded,
            accent: AppColors.cyan,
            child: Column(
              children: [
                _DofBar(r: r),
                const SizedBox(height: 12),
                StatGrid(children: [
                  StatTile(label: 'Near limit', value: m(r.nearM), sub: 'closest sharp plane', accent: AppColors.cyan),
                  StatTile(
                    label: 'Far limit',
                    value: r.farInfinite ? '∞ (infinity)' : m(r.farM),
                    sub: r.farInfinite ? 'beyond hyperfocal' : 'farthest sharp plane',
                    accent: AppColors.cyan,
                  ),
                  StatTile(
                    label: 'Total DOF',
                    value: r.totalM == double.infinity ? '∞' : m(r.totalM),
                    sub: r.totalM == double.infinity ? 'everything to infinity' : 'in-focus zone',
                    accent: AppColors.green,
                  ),
                  StatTile(
                    label: 'In front / behind',
                    value: '${r.inFrontPct.round()}% / ${r.behindPct.round()}%',
                    sub: '1/3 in front · 2/3 behind (typical)',
                    accent: AppColors.amber,
                  ),
                  StatTile(label: 'Hyperfocal distance', value: m(r.hyperfocalM), sub: 'focus here for ∞ sharpness'),
                  StatTile(
                    label: 'Magnification',
                    value: '1:${r.magnification <= 0 ? '—' : (1 / r.magnification).toStringAsFixed(1)}',
                    sub: 'at ${_distance.toStringAsFixed(1)} m',
                    accent: AppColors.violet,
                  ),
                ]),
                const SizedBox(height: 10),
                InfoBanner(
                  'CoC ${sensor.cocMm.toStringAsFixed(3)} mm for ${sensor.name}. Hyperfocal H = f²/(N·c) + f. At the hyperfocal distance everything from H/2 to infinity is acceptably sharp.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DofBar extends StatelessWidget {
  final DofResult r;
  const _DofBar({required this.r});
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(12)),
      child: CustomPaint(painter: _DofBarPainter(r), child: const SizedBox.expand()),
    );
  }
}

class _DofBarPainter extends CustomPainter {
  final DofResult r;
  _DofBarPainter(this.r);

  @override
  void paint(Canvas canvas, Size size) {
    const labelH = 14.0;
    final barTop = labelH, barH = size.height - labelH;
    final maxDist = r.farInfinite ? r.nearM * 6 + 5 : (r.farM * 1.15).clamp(0.5, 1e6).toDouble();
    final minDist = 0.0;
    double x(double d) => ((d - minDist) / (maxDist - minDist)).clamp(0.0, 1.0) * size.width;
    final track = Paint()..color = const Color(0xFF242B36);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, barTop, size.width, barH), const Radius.circular(6)), track);
    final nearX = x(r.nearM);
    final farX = r.farInfinite ? size.width : x(r.farM);
    final dofRect = Rect.fromLTRB(nearX, barTop, farX, barTop + barH);
    final grad = Paint()
      ..shader = const LinearGradient(colors: [Color(0xFF38BDF8), Color(0xFF34D399)], begin: Alignment.centerLeft, end: Alignment.centerRight)
          .createShader(dofRect);
    canvas.drawRRect(RRect.fromRectAndRadius(dofRect, const Radius.circular(5)), grad);
    // focus marker
    final fx = x(r.focusM);
    final p = Paint()
      ..color = AppColors.amber
      ..strokeWidth = 2.5;
    canvas.drawLine(Offset(fx, barTop - 3), Offset(fx, barTop + barH + 3), p);
    canvas.drawCircle(Offset(fx, barTop + barH / 2), 4, Paint()..color = AppColors.amber);
    void text(String s, double px, Color c, {bool alignRight = false}) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: 9.5, color: c, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
      )..layout();
      double dx = px - tp.width / 2;
      if (alignRight) dx = px - tp.width;
      dx = dx.clamp(0.0, size.width - tp.width).toDouble();
      tp.paint(canvas, Offset(dx, 0));
    }

    text('near ${r.nearM.toStringAsFixed(r.nearM < 10 ? 2 : 1)}m', nearX, AppColors.cyan);
    if (!r.farInfinite) text('far ${r.farM.toStringAsFixed(r.farM < 10 ? 2 : 1)}m', farX, AppColors.green, alignRight: true);
    text('focus ${r.focusM.toStringAsFixed(1)}m', fx, AppColors.amber);
  }

  @override
  bool shouldRepaint(covariant _DofBarPainter oldDelegate) => true;
}
