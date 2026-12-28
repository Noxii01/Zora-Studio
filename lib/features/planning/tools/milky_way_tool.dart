import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/math/optics_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';

class MilkyWayTool extends StatefulWidget {
  const MilkyWayTool({super.key});
  @override
  State<MilkyWayTool> createState() => _MilkyWayToolState();
}

class _MilkyWayToolState extends State<MilkyWayTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 0;
  double _bortle = 3;

  // Panorama planner
  double _focal = 24;
  int _sensorIdx = 0;
  bool _portrait = false;
  double _targetH = 180;
  double _targetV = 60;
  double _overlap = 30;

  @override
  Widget build(BuildContext context) {
    final lng = _loc.lng;
    final utc = solarDayStart(_date.year, _date.month, _date.day, lng).add(Duration(minutes: _minute));
    final core = galacticCore(utc, _loc.lat, lng);
    final moon = moonPosition(utc, _loc.lat, lng);
    final dark = astroDarkWindow(_date, _loc.lat, lng);
    final rating = milkyWayRating(
      coreElevation: core.pos.elevation,
      moonIllumination: moon.illumination,
      moonElevation: moon.elevation,
      bortle: _bortle,
    );
    final ratingLabel = rating >= 4.5
        ? 'Exceptional'
        : rating >= 3.5
            ? 'Great'
            : rating >= 2.5
                ? 'Good'
                : rating >= 1.5
                    ? 'Fair'
                    : 'Poor';

    final sensor = sensorFormats[_sensorIdx];
    final fov = computeFov(_focal, sensor, portrait: _portrait);
    final stepH = fov.horizontalDeg * (1 - _overlap / 100);
    final stepV = fov.verticalDeg * (1 - _overlap / 100);
    final cols = (_targetH / stepH).ceil().clamp(1, 200);
    final rows = (_targetV / stepV).ceil().clamp(1, 40);

    return ToolScaffold(
      title: 'Milky Way Panorama Planner',
      subtitle: 'Galactic core transit · quality rating · panorama math',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocationBar(location: _loc, onChanged: (l) => setState(() => _loc = l)),
          const SizedBox(height: 8),
          DateBar(date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 8),
          TimeSliderBar(
            minutes: _minute,
            onChanged: (m) => setState(() => _minute = m),
            label: 'Time at location (local solar time)',
            onNow: () {
              final now = localSolarTime(DateTime.now().toUtc(), lng);
              setState(() {
                _date = DateTime.now();
                _minute = (now.hour * 60 + now.minute).clamp(0, 1439);
              });
            },
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Galactic core quality',
            icon: Icons.auto_awesome_rounded,
            accent: AppColors.violet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$ratingLabel · ${rating.toStringAsFixed(1)} / 5',
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                          const SizedBox(height: 3),
                          Text(
                            rating >= 3.5
                                ? 'Great night to shoot the core — get to dark skies!'
                                : rating >= 2
                                    ? 'Workable, but moon or twilight will wash out contrast.'
                                    : 'The core is low, the moon is bright, or the sky is too bright.',
                            style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        Row(
                          children: List.generate(
                            5,
                            (i) => Icon(
                              rating >= i + 0.75
                                  ? Icons.star_rounded
                                  : rating >= i + 0.25
                                      ? Icons.star_half_rounded
                                      : Icons.star_border_rounded,
                              size: 20,
                              color: AppColors.amber,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text('${moon.illumination * 100 >= 0 ? (moon.illumination * 100).round() : 0}% moon',
                            style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ParamSlider(
                  label: 'Bortle class (light pollution)',
                  value: _bortle,
                  min: 1,
                  max: 9,
                  divisions: 8,
                  valueText: 'Bortle ${_bortle.round()}',
                  accent: AppColors.violet,
                  icon: Icons.brightness_3_rounded,
                  onChanged: (v) => setState(() => _bortle = v),
                ),
                StatGrid(children: [
                  StatTile(label: 'Core elevation now', value: '${core.pos.elevation.toStringAsFixed(1)}°', sub: _dirName(core.pos.azimuth), accent: core.pos.elevation > 0 ? AppColors.violet : AppColors.muted, icon: Icons.height_rounded),
                  StatTile(label: 'Core azimuth', value: '${core.pos.azimuth.round()}°', sub: 'galactic centre Sgr A*', accent: AppColors.cyan),
                  StatTile(label: 'Core transit', value: fmtHM(core.transit, lng), sub: 'peak ${core.maxElevation.toStringAsFixed(1)}° above horizon', accent: AppColors.amber, icon: Icons.vertical_align_top_rounded),
                  StatTile(label: 'Core above horizon', value: '${fmtHM(core.rise, lng)} → ${fmtHM(core.set, lng)}', sub: 'rise / set of the core', accent: AppColors.green),
                  StatTile(label: 'Astronomical dark', value: '${fmtHM(dark.astroDarkStart, lng)} → ${fmtHM(dark.astroDarkEnd, lng)}', sub: dark.length != null ? '${fmtDur(dark.length)} of true darkness' : 'no astronomical night', accent: AppColors.blue, icon: Icons.dark_mode_rounded),
                  StatTile(label: 'Moon', value: '${(moon.illumination * 100).round()}% ${moon.phaseName}', sub: '${moon.elevation.toStringAsFixed(0)}° alt · ${moon.distanceKm.round()} km', accent: AppColors.cyan, icon: Icons.nightlight_round),
                ]),
                const SizedBox(height: 10),
                InfoBanner(
                  'Shoot the core when it is > 15° above the horizon during astronomical darkness with the moon below the horizon. Try 14–24 mm f/2.8, ISO 3200, and use the Spot Stars tool for the exact shutter speed.',
                  color: AppColors.violet,
                  icon: Icons.tips_and_updates_outlined,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Multi-row panorama planner',
            icon: Icons.panorama_horizontal_rounded,
            accent: AppColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                ParamSlider(label: 'Focal length', value: _focal, min: 10, max: 135, divisions: 125, valueText: '${_focal.round()} mm', onChanged: (v) => setState(() => _focal = v)),
                SegPills<bool>(
                  options: const [false, true],
                  selected: _portrait,
                  labelOf: (v) => v ? 'Portrait frames (more detail)' : 'Landscape frames (fewer shots)',
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _portrait = v),
                ),
                ParamSlider(label: 'Target horizontal sweep', value: _targetH, min: 30, max: 360, divisions: 66, valueText: '${_targetH.round()}°', onChanged: (v) => setState(() => _targetH = v)),
                ParamSlider(label: 'Target vertical sweep', value: _targetV, min: 10, max: 150, divisions: 28, valueText: '${_targetV.round()}°', onChanged: (v) => setState(() => _targetV = v)),
                ParamSlider(label: 'Overlap between frames', value: _overlap, min: 15, max: 60, divisions: 9, valueText: '${_overlap.round()}%', accent: AppColors.cyan, onChanged: (v) => setState(() => _overlap = v)),
                const SizedBox(height: 6),
                StatGrid(children: [
                  StatTile(label: 'Frame FOV', value: '${fov.horizontalDeg.toStringAsFixed(1)}° × ${fov.verticalDeg.toStringAsFixed(1)}°', sub: 'per single exposure', accent: AppColors.cyan),
                  StatTile(label: 'Degrees per click', value: '${stepH.toStringAsFixed(1)}° H · ${stepV.toStringAsFixed(1)}° V', sub: 'rotate by this between frames'),
                  StatTile(label: 'Columns', value: '$cols', sub: 'horizontal frames', accent: AppColors.amber, icon: Icons.view_column_outlined),
                  StatTile(label: 'Rows', value: '$rows', sub: 'vertical frames', accent: AppColors.amber, icon: Icons.table_rows_outlined),
                  StatTile(label: 'Total frames', value: '${cols * rows}', sub: '$cols × $rows', accent: AppColors.green, icon: Icons.photo_library_outlined),
                  StatTile(label: 'Capture time @ 15 s', value: fmtDur(Duration(seconds: (cols * rows * 17))), sub: '15 s exposure + 2 s gap', accent: AppColors.violet, icon: Icons.timer_outlined),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dirName(double az) {
    const names = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    return 'azimuth ${names[((az / 22.5).round()) % 16]}';
  }
}
