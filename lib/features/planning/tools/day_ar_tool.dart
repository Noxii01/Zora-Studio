import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/ar_camera.dart';
import '../../../core/services/sensor_service.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class DayArTool extends StatefulWidget {
  const DayArTool({super.key});
  @override
  State<DayArTool> createState() => _DayArToolState();
}

class _DayArToolState extends State<DayArTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 1020;
  double _heading = 180; // view center azimuth
  double _pitch = 15; // view center elevation
  bool _useSensors = SensorService.liveSensorsAvailable;

  StreamSubscription<double>? _headSub;
  StreamSubscription<double>? _pitchSub;

  @override
  void initState() {
    super.initState();
    final now = localSolarTime(DateTime.now().toUtc(), _loc.lng);
    final nowMin = now.hour * 60 + now.minute;
    _minute = (nowMin >= 420 && nowMin <= 1140) ? nowMin : 1020;
    final sun = solarPosition(
      solarDayStart(_date.year, _date.month, _date.day, _loc.lng).add(Duration(minutes: _minute)),
      _loc.lat,
      _loc.lng,
    );
    _heading = sun.azimuth;
    _pitch = sun.elevation.clamp(0.0, 45.0);
    if (_useSensors) _bindSensors();
  }

  void _bindSensors() {
    _headSub?.cancel();
    _pitchSub?.cancel();
    _headSub = SensorService.headingDegrees().listen((h) {
      if (mounted) setState(() => _heading = wrap360(h));
    }, onError: (_) {});
    _pitchSub = SensorService.pitchDegrees().listen((p) {
      if (mounted) setState(() => _pitch = p.clamp(-25.0, 88.0));
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _headSub?.cancel();
    _pitchSub?.cancel();
    super.dispose();
  }

  DateTime _utcFor(int minute) =>
      solarDayStart(_date.year, _date.month, _date.day, _loc.lng).add(Duration(minutes: minute));

  int? _minOf(DateTime? t) {
    if (t == null) return null;
    final l = localSolarTime(t, _loc.lng);
    return l.hour * 60 + l.minute;
  }

  @override
  Widget build(BuildContext context) {
    final lat = _loc.lat, lng = _loc.lng;
    final utc = _utcFor(_minute);
    final sun = solarPosition(utc, lat, lng);
    final times = computeSunTimes(_date, lat, lng);
    final riseAz = times.sunrise != null ? solarPosition(times.sunrise!, lat, lng).azimuth : null;
    final setAz = times.sunset != null ? solarPosition(times.sunset!, lat, lng).azimuth : null;

    // Build the sun's daily path (5-minute resolution while above -12°)
    final start = solarDayStart(_date.year, _date.month, _date.day, lng);
    final arc = <SkyArcPoint>[];
    for (var m = 0; m <= 1440; m += 5) {
      final p = solarPosition(start.add(Duration(minutes: m)), lat, lng);
      if (p.elevation >= -12) arc.add(SkyArcPoint(p.azimuth, p.elevation, m));
    }

    final shadowRatio = sun.elevation > 0.5 ? 1 / math.tan(sun.elevation * deg2rad) : null;
    final shadowDir = wrap360(sun.azimuth + 180);

    return ToolScaffold(
      title: 'Day AR',
      subtitle: 'Live sun path · golden hour · shadow direction finder',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 1.25,
              child: LayoutBuilder(builder: (context, constraints) {
                final w = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    if (_useSensors) return; // sensors drive the view on device
                    setState(() {
                      _heading = wrap360(_heading - d.delta.dx * (68.0 / w));
                      _pitch = (_pitch - d.delta.dy * (68.0 / w)).clamp(-25.0, 88.0);
                    });
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xFF05070A)),
                      arCameraOrFallback(fallback: const SizedBox.expand()),
                      CustomPaint(
                        painter: DaySkyPainter(
                          arc: arc,
                          currentAz: sun.azimuth,
                          currentEl: sun.elevation,
                          centerAz: _heading,
                          centerEl: _pitch,
                          hfovDeg: 68,
                          sunriseAz: riseAz,
                          sunsetAz: setAz,
                          sunriseMin: _minOf(times.sunrise),
                          sunsetMin: _minOf(times.sunset),
                          drawBackground: !_useSensors,
                        ),
                      ),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xB30A0E14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_useSensors ? Icons.sensors_rounded : Icons.touch_app_rounded,
                                  size: 12, color: _useSensors ? AppColors.green : AppColors.cyan),
                              const SizedBox(width: 5),
                              Text(_useSensors ? 'LIVE SENSORS · point your phone' : 'SIMULATED VIEWFINDER · drag to look around',
                                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: _MiniButton(
                          icon: Icons.center_focus_strong_rounded,
                          label: 'Center on sun',
                          onTap: () => setState(() {
                            _heading = sun.azimuth;
                            _pitch = sun.elevation.clamp(-15.0, 88.0);
                          }),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),
          if (sun.elevation < -0.5)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InfoBanner(
                'The sun is ${(-sun.elevation).toStringAsFixed(1)}° below the horizon at this time. Scrub the time slider to daytime, or use the Night AR tool for stars and the Milky Way.',
                color: AppColors.violet,
                icon: Icons.nightlight_round,
              ),
            ),
          LocationBar(location: _loc, onChanged: (l) => setState(() => _loc = l)),
          const SizedBox(height: 8),
          DateBar(date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 8),
          TimeSliderBar(
            minutes: _minute,
            label: 'Time at location (local solar time)',
            onChanged: (m) => setState(() => _minute = m),
            onNow: () {
              final now = localSolarTime(DateTime.now().toUtc(), lng);
              setState(() {
                _date = DateTime.now();
                _minute = (now.hour * 60 + now.minute).clamp(0, 1439);
              });
            },
          ),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(
              children: [
                if (SensorService.liveSensorsAvailable) ...[
                  SegPills<bool>(
                    options: const [true, false],
                    selected: _useSensors,
                    labelOf: (v) => v ? 'Live camera + sensors' : 'Touch look-around',
                    accent: AppColors.green,
                    onSelected: (v) {
                      setState(() => _useSensors = v);
                      if (v) {
                        _bindSensors();
                      } else {
                        _headSub?.cancel();
                        _pitchSub?.cancel();
                      }
                    },
                  ),
                ],
                ParamSlider(
                  label: 'Heading (azimuth of view)',
                  value: _heading,
                  min: 0,
                  max: 360,
                  divisions: 360,
                  valueText: '${_heading.round().toString().padLeft(3, '0')}°',
                  icon: Icons.explore_outlined,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _heading = v),
                ),
                ParamSlider(
                  label: 'Pitch (elevation of view)',
                  value: _pitch,
                  min: -25,
                  max: 88,
                  divisions: 113,
                  valueText: '${_pitch.round()}°',
                  icon: Icons.height_rounded,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _pitch = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Sun & shadows at ${_minute ~/ 60}:${(_minute % 60).toString().padLeft(2, '0')}',
            icon: Icons.wb_sunny_outlined,
            accent: AppColors.cyan,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(label: 'Sun elevation', value: '${sun.elevation.toStringAsFixed(1)}°', sub: sun.elevation > 0 ? 'above the horizon' : 'below the horizon', accent: sun.elevation > 0 ? AppColors.amber : AppColors.violet, icon: Icons.height_rounded),
                  StatTile(label: 'Sun azimuth', value: '${sun.azimuth.round()}°', sub: _dirName(sun.azimuth), accent: AppColors.cyan, icon: Icons.explore_outlined),
                  StatTile(label: 'Shadow direction', value: sun.elevation > 0 ? '${shadowDir.round()}°' : '—', sub: sun.elevation > 0 ? 'points toward ${_dirName(shadowDir)}' : 'no direct sun', accent: AppColors.amber, icon: Icons.dark_mode_outlined),
                  StatTile(label: 'Shadow length', value: shadowRatio != null ? '${shadowRatio.toStringAsFixed(2)} × height' : '—', sub: 'per 1 m tall subject', accent: AppColors.green, icon: Icons.straighten_rounded),
                ]),
                const SizedBox(height: 8),
                const InfoBanner(
                  'The amber curve is the sun\'s true daily path; dots are hourly markers (hollow = below the horizon). The sun disc sits at its real azimuth and elevation for the selected time, so at golden hour you can see exactly where it will set relative to your foreground.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Golden & blue hour',
            icon: Icons.wb_twilight_rounded,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(label: 'Sunrise', value: fmtHM(times.sunrise, lng), sub: riseAz != null ? 'azimuth ${riseAz.round()}°' : '—', accent: AppColors.amber),
                  StatTile(label: 'Sunset', value: fmtHM(times.sunset, lng), sub: setAz != null ? 'azimuth ${setAz.round()}°' : '—', accent: AppColors.orange),
                  StatTile(label: 'Golden hour AM', value: '${fmtHM(times.goldenMorningStart, lng)} → ${fmtHM(times.goldenMorningEnd, lng)}', sub: times.goldenMorning != null ? fmtDur(times.goldenMorning) : 'none', accent: AppColors.amber),
                  StatTile(label: 'Golden hour PM', value: '${fmtHM(times.goldenEveningStart, lng)} → ${fmtHM(times.goldenEveningEnd, lng)}', sub: times.goldenEvening != null ? fmtDur(times.goldenEvening) : 'none', accent: AppColors.amber),
                  StatTile(label: 'Blue hour AM', value: '${fmtHM(times.civilDawn, lng)} → ${fmtHM(times.goldenMorningStart, lng)}', sub: times.blueMorning != null ? fmtDur(times.blueMorning) : 'none', accent: AppColors.blue),
                  StatTile(label: 'Blue hour PM', value: '${fmtHM(times.goldenEveningEnd, lng)} → ${fmtHM(times.civilDusk, lng)}', sub: times.blueEvening != null ? fmtDur(times.blueEvening) : 'none', accent: AppColors.blue),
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
    return names[((az / 22.5).round()) % 16];
  }
}

class _MiniButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _MiniButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xCC0A0E14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.amber.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.amber),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.amber)),
          ],
        ),
      ),
    );
  }
}
