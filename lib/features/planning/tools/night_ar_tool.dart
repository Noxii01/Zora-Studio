import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/ar_camera.dart';
import '../../../core/services/sensor_service.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class NightArTool extends StatefulWidget {
  const NightArTool({super.key});
  @override
  State<NightArTool> createState() => _NightArToolState();
}

class _NightArToolState extends State<NightArTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 0;
  double _heading = 180;
  double _pitch = 35;
  double _hfov = 78;
  double _bortle = 3;
  bool _useSensors = SensorService.liveSensorsAvailable;

  bool _constellations = true;
  bool _milkyWay = true;
  bool _planets = true;
  bool _messier = false;
  bool _ecliptic = false;
  bool _labels = true;

  StreamSubscription<double>? _headSub;
  StreamSubscription<double>? _pitchSub;

  @override
  void initState() {
    super.initState();
    final now = localSolarTime(DateTime.now().toUtc(), _loc.lng);
    _minute = (now.hour * 60 + now.minute + 720) % 1440; // default around midnight
    final utc = solarDayStart(_date.year, _date.month, _date.day, _loc.lng).add(Duration(minutes: _minute));
    final core = radecToHorizontal(galacticCoreRa, galacticCoreDec, utc, _loc.lat, _loc.lng);
    _heading = core.azimuth;
    _pitch = core.elevation.clamp(10.0, 70.0);
    if (_useSensors) _bindSensors();
  }

  void _bindSensors() {
    _headSub?.cancel();
    _pitchSub?.cancel();
    _headSub = SensorService.headingDegrees().listen((h) {
      if (mounted) setState(() => _heading = wrap360(h));
    }, onError: (_) {});
    _pitchSub = SensorService.pitchDegrees().listen((p) {
      if (mounted) setState(() => _pitch = p.clamp(-10.0, 88.0));
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _headSub?.cancel();
    _pitchSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lat = _loc.lat, lng = _loc.lng;
    final utc = solarDayStart(_date.year, _date.month, _date.day, lng).add(Duration(minutes: _minute));
    final lst = localSiderealDeg(utc, lng);
    final sun = solarPosition(utc, lat, lng);
    final moon = moonPosition(utc, lat, lng);
    final core = equatorialToHorizontal(galacticCoreRa, galacticCoreDec, lst, lat);
    final dark = astroDarkWindow(_date, lat, lng);
    final rating = milkyWayRating(
      coreElevation: core.elevation,
      moonIllumination: moon.illumination,
      moonElevation: moon.elevation,
      bortle: _bortle,
    );
    final planetsUp = planetPositions(utc, lat, lng).where((p) => p.elevation > 0).toList()
      ..sort((a, b) => b.elevation.compareTo(a.elevation));
    final isDark = sun.elevation < -18;

    final toggles = <Widget>[
      _toggle('Labels', _labels, (v) => setState(() => _labels = v), AppColors.amber),
      _toggle('Constellations', _constellations, (v) => setState(() => _constellations = v), AppColors.cyan),
      _toggle('Milky Way', _milkyWay, (v) => setState(() => _milkyWay = v), AppColors.violet),
      _toggle('Planets', _planets, (v) => setState(() => _planets = v), AppColors.orange),
      _toggle('Messier', _messier, (v) => setState(() => _messier = v), AppColors.pink),
      _toggle('Ecliptic', _ecliptic, (v) => setState(() => _ecliptic = v), AppColors.amber),
    ];

    return ToolScaffold(
      title: 'Night AR',
      subtitle: 'Point at the sky · stars, Milky Way, planets & constellations',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 1.1,
              child: LayoutBuilder(builder: (context, constraints) {
                final w = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    if (_useSensors) return;
                    setState(() {
                      _heading = wrap360(_heading - d.delta.dx * (_hfov / w));
                      _pitch = (_pitch - d.delta.dy * (_hfov / w)).clamp(-15.0, 86.0);
                    });
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xFF03050B)),
                      arCameraOrFallback(fallback: const SizedBox.expand()),
                      CustomPaint(
                        painter: NightSkyPainter(
                          centerAz: _heading,
                          centerEl: _pitch,
                          hfovDeg: _hfov,
                          lstDeg: lst,
                          latDeg: lat,
                          utc: utc,
                          lngDeg: lng,
                          showLabels: _labels,
                          showConstellations: _constellations,
                          showMilkyWay: _milkyWay,
                          showPlanets: _planets,
                          showMessier: _messier,
                          showEcliptic: _ecliptic,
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
                              Text(_useSensors ? 'LIVE SENSORS · aim at the sky' : 'SIMULATED SKY · drag to look around',
                                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _heading = core.azimuth;
                            _pitch = core.elevation.clamp(-10.0, 86.0);
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xCC0A0E14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.violet.withValues(alpha: 0.7)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_awesome_rounded, size: 13, color: AppColors.violet),
                                SizedBox(width: 5),
                                Text('Center on core', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.violet)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),
          if (!isDark)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InfoBanner(
                sun.elevation > -6
                    ? 'Twilight or daylight at this time (sun ${sun.elevation.toStringAsFixed(0)}°) — faint stars are washed out. Scrub the time to the astro-dark window.'
                    : 'Nautical twilight (sun ${sun.elevation.toStringAsFixed(1)}°) — only the brightest stars show. True astro darkness starts below −18°.',
                color: AppColors.amber,
                icon: Icons.wb_twilight_rounded,
              ),
            ),
          LocationBar(location: _loc, onChanged: (l) => setState(() => _loc = l)),
          const SizedBox(height: 8),
          DateBar(date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 8),
          TimeSliderBar(
            minutes: _minute,
            label: 'Sky time (local solar time)',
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
          Wrap(spacing: 0, runSpacing: 0, children: toggles),
          const SizedBox(height: 4),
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
                ParamSlider(label: 'Heading (azimuth)', value: _heading, min: 0, max: 360, divisions: 360, valueText: '${_heading.round().toString().padLeft(3, '0')}°', icon: Icons.explore_outlined, accent: AppColors.cyan, onChanged: (v) => setState(() => _heading = v)),
                ParamSlider(label: 'Pitch (elevation)', value: _pitch, min: -15, max: 86, divisions: 101, valueText: '${_pitch.round()}°', icon: Icons.height_rounded, accent: AppColors.cyan, onChanged: (v) => setState(() => _pitch = v)),
                ParamSlider(label: 'Field of view', value: _hfov, min: 32, max: 130, divisions: 49, valueText: '${_hfov.round()}°', icon: Icons.zoom_out_map_rounded, accent: AppColors.violet, onChanged: (v) => setState(() => _hfov = v)),
                ParamSlider(label: 'Bortle class at your spot', value: _bortle, min: 1, max: 9, divisions: 8, valueText: 'Bortle ${_bortle.round()}', icon: Icons.brightness_3_rounded, accent: AppColors.violet, onChanged: (v) => setState(() => _bortle = v)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'What is up right now',
            icon: Icons.nights_stay_rounded,
            accent: AppColors.violet,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(label: 'Sky darkness', value: '${sun.elevation.toStringAsFixed(1)}°', sub: sun.elevation < -18 ? 'astronomical night' : (sun.elevation < -6 ? 'twilight' : 'daylight'), accent: sun.elevation < -18 ? AppColors.green : AppColors.amber, icon: sun.elevation < -18 ? Icons.dark_mode_rounded : Icons.wb_twilight_rounded),
                  StatTile(label: 'Milky Way score', value: '${rating.toStringAsFixed(1)} / 5', sub: rating >= 3.5 ? 'great conditions' : (rating >= 2 ? 'workable' : 'poor — check moon/core'), accent: rating >= 3.5 ? AppColors.green : (rating >= 2 ? AppColors.amber : AppColors.red), icon: Icons.auto_awesome_rounded),
                  StatTile(label: 'Galactic core', value: 'alt ${core.elevation.toStringAsFixed(0)}° · az ${core.azimuth.round()}°', sub: core.elevation > 0 ? 'above the horizon' : 'below the horizon', accent: core.elevation > 0 ? AppColors.violet : AppColors.muted, icon: Icons.blur_on_rounded),
                  StatTile(label: 'Moon', value: '${(moon.illumination * 100).round()}% · ${moon.elevation.toStringAsFixed(0)}°', sub: '${moon.phaseName} · az ${moon.azimuth.round()}°', accent: moon.elevation > 0 ? AppColors.amber : AppColors.cyan, icon: Icons.nightlight_round),
                  StatTile(label: 'Astronomical dark', value: '${fmtHM(dark.astroDarkStart, lng)} → ${fmtHM(dark.astroDarkEnd, lng)}', sub: dark.length != null ? '${fmtDur(dark.length)} of true night' : 'no astro darkness tonight', accent: AppColors.blue, icon: Icons.dark_mode_outlined),
                  StatTile(label: 'Planets up', value: planetsUp.isEmpty ? 'None' : planetsUp.map((p) => p.name).join(', '), sub: planetsUp.isEmpty ? 'none above the horizon' : planetsUp.map((p) => '${p.name} ${p.elevation.round()}°').join(' · '), accent: AppColors.cyan, icon: Icons.public_rounded),
                ]),
                const SizedBox(height: 10),
                const InfoBanner(
                  'On iPhone and Android the live camera feed is overlaid with real magnetometer and tilt data, so you can sweep the phone across the sky to locate the galactic core, planets and constellations. On Web, drag the simulated sky instead.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged, Color color) {
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: value ? color.withValues(alpha: 0.16) : AppColors.cardAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: value ? color : AppColors.border),
          ),
          child: Text(label,
              style: TextStyle(fontSize: 11, fontWeight: value ? FontWeight.w700 : FontWeight.w500, color: value ? color : AppColors.muted)),
        ),
      ),
    );
  }
}
