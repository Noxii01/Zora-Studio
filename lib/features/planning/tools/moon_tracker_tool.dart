import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class MoonTrackerTool extends StatefulWidget {
  const MoonTrackerTool({super.key});
  @override
  State<MoonTrackerTool> createState() => _MoonTrackerToolState();
}

class _MoonTrackerToolState extends State<MoonTrackerTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 720;

  DateTime _utcFor(int minute) =>
      solarDayStart(_date.year, _date.month, _date.day, _loc.lng).add(Duration(minutes: minute));

  @override
  Widget build(BuildContext context) {
    final lng = _loc.lng;
    final utc = _utcFor(_minute);
    final moon = moonPosition(utc, _loc.lat, lng);
    final times = computeMoonTimes(_date, _loc.lat, lng);
    final daysInMonth = DateTime(_date.year, _date.month + 1, 0).day;
    final firstWeekday = DateTime(_date.year, _date.month, 1).weekday; // 1 = Mon

    return ToolScaffold(
      title: 'Moon & Supermoon Tracker',
      subtitle: 'Rise · set · illumination · distance · lunar calendar',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocationBar(location: _loc, onChanged: (l) => setState(() => _loc = l)),
          const SizedBox(height: 8),
          DateBar(date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 8),
          TimeSliderBar(minutes: _minute, onChanged: (m) => setState(() => _minute = m), label: 'Time at location (local solar time)'),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                MoonPhaseIcon(phaseCycle: moon.phaseAngle, size: 78),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(moon.phaseName,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                          ),
                          if (moon.isSupermoon) ...[
                            const SizedBox(width: 6),
                            const TinyTag('SUPERMOON', color: AppColors.amber, icon: Icons.auto_awesome_rounded),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('${(moon.illumination * 100).toStringAsFixed(1)}% illuminated · age ${moon.ageDays.toStringAsFixed(1)} days',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(moon.waxing ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 14, color: AppColors.cyan),
                          const SizedBox(width: 5),
                          Text(moon.waxing ? 'Waxing (growing)' : 'Waning (shrinking)', style: const TextStyle(fontSize: 12, color: AppColors.cyan, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('${moon.distanceKm.round()} km from Earth', style: const TextStyle(fontSize: 12, color: AppColors.text, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Live moon position',
            icon: Icons.nightlight_round,
            accent: AppColors.cyan,
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1.3,
                  child: CustomPaint(
                    painter: SunDialPainter(
                      azimuth: moon.azimuth,
                      elevation: moon.elevation,
                      label: 'Moon',
                      color: const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                StatGrid(children: [
                  StatTile(label: 'Moonrise', value: fmtHM(times.moonrise, lng), sub: 'azimuth at rise', accent: AppColors.cyan, icon: Icons.arrow_upward_rounded),
                  StatTile(label: 'Moonset', value: fmtHM(times.moonset, lng), sub: 'azimuth at set', accent: AppColors.violet, icon: Icons.arrow_downward_rounded),
                  StatTile(label: 'Meridian transit', value: fmtHM(times.transit, lng), sub: 'highest point ${times.maxElevation.toStringAsFixed(1)}°', accent: AppColors.amber, icon: Icons.vertical_align_top_rounded),
                  StatTile(
                    label: 'Distance to Earth',
                    value: '${(moon.distanceKm / 1000).toStringAsFixed(1)}k km',
                    sub: moon.isSupermoon
                        ? 'Supermoon! Near perigee'
                        : moon.isMicromoon
                            ? 'Micromoon — near apogee'
                            : 'Perigee 356,500 · Apogee 406,700 km',
                    accent: moon.isSupermoon ? AppColors.amber : AppColors.text,
                    icon: Icons.public_rounded,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Lunar calendar · ${_monthName(_date.month)} ${_date.year}',
            icon: Icons.calendar_month_rounded,
            subtitle: 'Tap any day to jump to it · phase shown at local noon',
            child: Column(
              children: [
                Row(
                  children: [
                    for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                      Expanded(child: Center(child: Text(w, style: const TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w700)))),
                  ],
                ),
                const SizedBox(height: 6),
                LayoutBuilder(builder: (context, c) {
                  final cellW = c.maxWidth / 7;
                  final cells = <Widget>[];
                  for (var i = 0; i < firstWeekday - 1; i++) {
                    cells.add(SizedBox(width: cellW, height: 58));
                  }
                  for (var d = 1; d <= daysInMonth; d++) {
                    final noonUtc = solarDayStart(_date.year, _date.month, d, lng).add(const Duration(hours: 12));
                    final phase = moonPosition(noonUtc, _loc.lat, lng).phaseAngle;
                    final selected = d == _date.day;
                    cells.add(SizedBox(
                      width: cellW,
                      height: 58,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _date = DateTime(_date.year, _date.month, d)),
                        child: Container(
                          margin: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: selected ? AppColors.amber.withValues(alpha: 0.14) : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: selected ? AppColors.amber : Colors.transparent),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              MoonPhaseIcon(phaseCycle: phase, size: 26),
                              const SizedBox(height: 2),
                              Text('$d',
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                                      color: selected ? AppColors.amber : AppColors.muted)),
                            ],
                          ),
                        ),
                      ),
                    ));
                  }
                  return Wrap(children: cells);
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          InfoBanner(
            'Full moons near perigee (< 360,000 km) appear up to 14% larger and 30% brighter — the "Supermoon". Lunar position uses Meeus periodic terms; times are local solar time at the selected longitude.',
          ),
        ],
      ),
    );
  }

  String _monthName(int m) => const ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][m];
}
