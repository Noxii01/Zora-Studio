import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class NightSkyMapTool extends StatefulWidget {
  const NightSkyMapTool({super.key});
  @override
  State<NightSkyMapTool> createState() => _NightSkyMapToolState();
}

class _NightSkyMapToolState extends State<NightSkyMapTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 780; // 13:00 local solar — override freely; default is a visible sky
  double _centerAz = 180;
  double _centerEl = 38;
  double _hfov = 95;

  bool _constellations = true;
  bool _milkyWay = true;
  bool _planets = true;
  bool _messier = true;
  bool _ecliptic = true;
  bool _labels = true;

  // gesture tracking
  double _gAz = 180, _gEl = 38, _gFov = 95;

  @override
  void initState() {
    super.initState();
    // Start at local midnight so the sky is immediately interesting.
    final now = localSolarTime(DateTime.now().toUtc(), _loc.lng);
    _minute = ((now.hour * 60 + now.minute) + 360) % 1440;
  }

  void _gotoConstellation(Constellation c, double lat, double lng, double lst) {
    double raSum = 0, decSum = 0;
    var n = 0;
    for (final line in c.lines) {
      for (final name in line) {
        final s = starByName(name);
        if (s == null) continue;
        raSum += s.ra;
        decSum += s.dec;
        n++;
      }
    }
    if (n == 0) return;
    final h = equatorialToHorizontal(raSum / n, decSum / n, lst, lat);
    setState(() {
      _centerAz = h.azimuth;
      _centerEl = h.elevation.clamp(-10.0, 80.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lng = _loc.lng, lat = _loc.lat;
    final utc = solarDayStart(_date.year, _date.month, _date.day, lng).add(Duration(minutes: _minute));
    final lst = localSiderealDeg(utc, lng);
    final planets = planetPositions(utc, lat, lng);
    final visiblePlanets = planets.where((p) => p.elevation > 0).toList()
      ..sort((a, b) => b.elevation.compareTo(a.elevation));
    final starsUp = brightStars.where((s) => equatorialToHorizontal(s.ra, s.dec, lst, lat).elevation > 15).length;
    final mwCore = equatorialToHorizontal(galacticCoreRa, galacticCoreDec, lst, lat);

    final layerChips = <Widget>[
      _chip('Stars', Icons.star_rounded, _labels, (v) => setState(() => _labels = v), AppColors.amber),
      _chip('Constellations', Icons.polyline_rounded, _constellations, (v) => setState(() => _constellations = v), AppColors.cyan),
      _chip('Milky Way', Icons.blur_on_rounded, _milkyWay, (v) => setState(() => _milkyWay = v), AppColors.violet),
      _chip('Planets', Icons.public_rounded, _planets, (v) => setState(() => _planets = v), AppColors.amber),
      _chip('Messier', Icons.blur_circular_rounded, _messier, (v) => setState(() => _messier = v), AppColors.pink),
      _chip('Ecliptic', Icons.timeline_rounded, _ecliptic, (v) => setState(() => _ecliptic = v), AppColors.amber),
    ];

    return ToolScaffold(
      title: 'Night Sky Map',
      subtitle: 'Interactive 360° star chart · Milky Way · planets · Messier objects',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF04070E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: LayoutBuilder(builder: (context, constraints) {
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: (_) {
                          _gAz = _centerAz;
                          _gEl = _centerEl;
                          _gFov = _hfov;
                        },
                        onScaleUpdate: (d) {
                          final pxPerDeg = _hfov / math.max(1, constraints.maxWidth);
                          setState(() {
                            _hfov = (_gFov / d.scale).clamp(28.0, 140.0);
                            _centerAz = wrap360(_gAz - d.focalPointDelta.dx * pxPerDeg);
                            _centerEl = (_gEl + d.focalPointDelta.dy * pxPerDeg).clamp(-20.0, 86.0);
                          });
                        },
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: NightSkyPainter(
                            centerAz: _centerAz,
                            centerEl: _centerEl,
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
                          ),
                        ),
                      );
                    }),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1018),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.pan_tool_alt_outlined, size: 13, color: AppColors.muted),
                        const SizedBox(width: 5),
                        const Expanded(
                          child: Text('Drag to pan · pinch to zoom',
                              style: TextStyle(fontSize: 10, color: AppColors.muted)),
                        ),
                        Text('HDG ${_centerAz.round().toString().padLeft(3, '0')}°  ALT ${_centerEl.round()}°  FOV ${_hfov.round()}°',
                            style: const TextStyle(
                                fontSize: 10, color: AppColors.cyan, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 0, runSpacing: 0, children: layerChips),
          const SizedBox(height: 4),
          SectionCard(
            title: 'Sky tonight',
            icon: Icons.nights_stay_rounded,
            accent: AppColors.violet,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(label: 'Local sidereal time', value: '${(lst / 15).floor().toString().padLeft(2, '0')}h ${(((lst / 15) % 1) * 60).round().toString().padLeft(2, '0')}m', sub: '${lst.toStringAsFixed(1)}° · LST', accent: AppColors.cyan, icon: Icons.schedule_rounded),
                  StatTile(label: 'Bright stars >15°', value: '$starsUp', sub: 'of ${brightStars.length} catalogued', accent: AppColors.amber, icon: Icons.star_rounded),
                  StatTile(label: 'Galactic core', value: '${mwCore.elevation.toStringAsFixed(1)}°', sub: 'azimuth ${mwCore.azimuth.round()}° · Sgr A*', accent: AppColors.violet, icon: Icons.auto_awesome_rounded),
                  StatTile(label: 'Planets above horizon', value: '${visiblePlanets.length}', sub: visiblePlanets.isEmpty ? 'none right now' : visiblePlanets.map((p) => p.name).join(', '), accent: AppColors.green, icon: Icons.public_rounded),
                ]),
                if (visiblePlanets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final p in visiblePlanets)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.14), shape: BoxShape.circle),
                            child: Text(p.symbol, style: const TextStyle(fontSize: 12, color: AppColors.amber, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 9),
                          Expanded(child: Text(p.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                          Text('alt ${p.elevation.toStringAsFixed(0)}° · az ${p.azimuth.round()}°',
                              style: const TextStyle(fontSize: 11, color: AppColors.muted, fontFeatures: [FontFeature.tabularFigures()])),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Jump to a constellation',
            icon: Icons.my_location_rounded,
            subtitle: 'Centres the chart on the constellation centre; dimmed names are below the horizon',
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in majorConstellations)
                  Builder(builder: (_) {
                    final s = starByName(c.lines.first.first);
                    final up = s == null ? false : equatorialToHorizontal(s.ra, s.dec, lst, lat).elevation > -5;
                    return GestureDetector(
                      onTap: () => _gotoConstellation(c, lat, lng, lst),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: up ? AppColors.cardAlt : AppColors.cardAlt.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: up ? AppColors.border : AppColors.border.withValues(alpha: 0.5)),
                        ),
                        child: Text(c.name, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: up ? AppColors.text : AppColors.muted)),
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'All 88 constellations',
            icon: Icons.auto_awesome_mosaic_outlined,
            subtitle: 'IAU constellation names',
            child: Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final n in all88Constellations)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
                    child: Text(n, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'The chart uses your chosen location and time: stars, constellations, the galactic band, ecliptic, Messier objects and planets are projected with a true rectilinear camera projection. Milestone sky watching — 100% offline.',
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, IconData icon, bool value, ValueChanged<bool> onChanged, Color color) {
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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: value ? color : AppColors.muted),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(fontSize: 11, fontWeight: value ? FontWeight.w700 : FontWeight.w500, color: value ? color : AppColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
