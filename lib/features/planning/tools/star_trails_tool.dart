import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class StarTrailsTool extends StatefulWidget {
  const StarTrailsTool({super.key});
  @override
  State<StarTrailsTool> createState() => _StarTrailsToolState();
}

class _StarTrailsToolState extends State<StarTrailsTool> {
  bool _byAngle = false;
  double _exposure = 20;
  double _gap = 2;
  double _minutes = 120;
  double _angle = 90;
  double _dec = 0;

  @override
  Widget build(BuildContext context) {
    final r = computeStarTrails(
      exposureSec: _exposure,
      gapSec: _gap,
      totalMinutes: _byAngle ? 0 : _minutes,
      targetAngleDeg: _byAngle ? _angle : 0,
      declinationDeg: _dec,
    );
    final interval = _exposure + _gap;
    return ToolScaffold(
      title: 'Star Trails Calculator',
      subtitle: 'Plan total frames, shooting time & arc rotation',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Shooting parameters',
            icon: Icons.nights_stay_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<bool>(
                  options: const [false, true],
                  selected: _byAngle,
                  labelOf: (v) => v ? 'Target trail angle' : 'Total shooting time',
                  onSelected: (v) => setState(() => _byAngle = v),
                ),
                ParamSlider(
                  label: 'Exposure per frame',
                  value: _exposure,
                  min: 1,
                  max: 120,
                  divisions: 119,
                  valueText: '${_exposure.round()} s',
                  icon: Icons.shutter_speed_rounded,
                  onChanged: (v) => setState(() => _exposure = v),
                ),
                ParamSlider(
                  label: 'Interval gap (camera write time)',
                  value: _gap,
                  min: 0,
                  max: 10,
                  divisions: 20,
                  valueText: '${_gap.toStringAsFixed(1)} s',
                  onChanged: (v) => setState(() => _gap = v),
                ),
                if (_byAngle)
                  ParamSlider(
                    label: 'Desired star trail arc',
                    value: _angle,
                    min: 10,
                    max: 360,
                    divisions: 70,
                    valueText: '${_angle.round()}°',
                    onChanged: (v) => setState(() => _angle = v),
                  )
                else
                  ParamSlider(
                    label: 'Total shooting duration',
                    value: _minutes,
                    min: 10,
                    max: 720,
                    divisions: 71,
                    valueText: _minutes >= 60
                        ? '${(_minutes / 60).toStringAsFixed(1)} h'
                        : '${_minutes.round()} min',
                    onChanged: (v) => setState(() => _minutes = v),
                  ),
                ParamSlider(
                  label: 'Star declination (0° = celestial equator)',
                  value: _dec,
                  min: 0,
                  max: 80,
                  divisions: 16,
                  valueText: '${_dec.round()}°',
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _dec = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Shooting plan',
            icon: Icons.timeline_rounded,
            accent: AppColors.cyan,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(
                    label: 'Total frames',
                    value: '${r.frames}',
                    sub: 'interval ${interval.toStringAsFixed(1)} s (exposure + gap)',
                    accent: AppColors.cyan,
                    icon: Icons.photo_camera_back_outlined,
                  ),
                  StatTile(
                    label: 'Total shooting time',
                    value: fmtDur(Duration(seconds: (r.totalMinutes * 60).round())),
                    sub: '${r.totalMinutes.toStringAsFixed(1)} minutes',
                    accent: AppColors.amber,
                  ),
                  StatTile(
                    label: 'Star trail arc',
                    value: '${r.trailDegrees.toStringAsFixed(1)}°',
                    sub: 'integrated open-shutter rotation',
                    accent: AppColors.green,
                  ),
                  StatTile(
                    label: 'Arc per frame',
                    value: '${r.perFrameDeg.toStringAsFixed(3)}°',
                    sub: '${siderealRateDegPerHour.toStringAsFixed(2)}°/h before declination',
                    accent: AppColors.violet,
                  ),
                ]),
                const SizedBox(height: 10),
                InfoBanner(
                  'Stars rotate 360° in one sidereal day (23h 56m 04s) = ${siderealRateDegPerHour.toStringAsFixed(2)}°/hour. Closer to Polaris (declination → 90°) trails are shorter: arc × cos(dec). Stack the ${r.frames} frames in any free desktop stacker — or shoot one long ${fmtDur(Duration(seconds: (r.totalMinutes * 60).round()))} exposure with an ND filter.',
                  color: AppColors.amber,
                  icon: Icons.lightbulb_outline_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
