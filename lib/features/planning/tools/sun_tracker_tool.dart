import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class SunTrackerTool extends StatefulWidget {
  const SunTrackerTool({super.key});
  @override
  State<SunTrackerTool> createState() => _SunTrackerToolState();
}

class _SunTrackerToolState extends State<SunTrackerTool> {
  UserLocation _loc = defaultLocation;
  DateTime _date = DateTime.now();
  int _minute = 720;

  @override
  void initState() {
    super.initState();
    final now = localSolarTime(DateTime.now().toUtc(), _loc.lng);
    _minute = now.hour * 60 + now.minute;
  }

  DateTime _utcFor(int minute) =>
      solarDayStart(_date.year, _date.month, _date.day, _loc.lng).add(Duration(minutes: minute));

  @override
  Widget build(BuildContext context) {
    final times = computeSunTimes(_date, _loc.lat, _loc.lng);
    final utc = _utcFor(_minute);
    final pos = solarPosition(utc, _loc.lat, _loc.lng);
    final riseAz = times.sunrise != null ? solarPosition(times.sunrise!, _loc.lat, _loc.lng).azimuth : null;
    final setAz = times.sunset != null ? solarPosition(times.sunset!, _loc.lat, _loc.lng).azimuth : null;
    final lng = _loc.lng;
    final riseMin = times.sunrise != null ? localSolarTime(times.sunrise!, lng).hour * 60 + localSolarTime(times.sunrise!, lng).minute : -1;
    final setMin = times.sunset != null ? localSolarTime(times.sunset!, lng).hour * 60 + localSolarTime(times.sunset!, lng).minute : -1;

    return ToolScaffold(
      title: 'Sun Tracker',
      subtitle: 'Sunrise · sunset · golden & blue hour · live sun dial',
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
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1.25,
                  child: CustomPaint(
                    painter: SunDialPainter(
                      azimuth: pos.azimuth,
                      elevation: pos.elevation,
                      sunriseAz: riseAz,
                      sunsetAz: setAz,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 22,
                  child: CustomPaint(painter: DayBarPainter(sunriseMin: riseMin, sunsetMin: setMin, nowMin: _minute)),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: const [
                    Text('00:00', style: TextStyle(fontSize: 9, color: AppColors.muted)),
                    Text('06:00', style: TextStyle(fontSize: 9, color: AppColors.muted)),
                    Text('12:00', style: TextStyle(fontSize: 9, color: AppColors.muted)),
                    Text('18:00', style: TextStyle(fontSize: 9, color: AppColors.muted)),
                    Text('24:00', style: TextStyle(fontSize: 9, color: AppColors.muted)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (times.polarDay || times.polarNight)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InfoBanner(
                times.polarDay
                    ? 'Midnight sun: the sun stays above the horizon all day at this latitude.'
                    : 'Polar night: the sun never rises above the horizon on this date.',
                color: times.polarDay ? AppColors.amber : AppColors.violet,
                icon: Icons.info_outline,
              ),
            ),
          SectionCard(
            title: 'Sun position at ${_minute ~/ 60}:${(_minute % 60).toString().padLeft(2, '0')}',
            icon: Icons.wb_sunny_outlined,
            child: StatGrid(children: [
              StatTile(label: 'Elevation', value: '${pos.elevation.toStringAsFixed(1)}°', sub: pos.elevation > 0 ? 'above horizon' : 'below horizon', accent: pos.elevation > 0 ? AppColors.amber : AppColors.violet, icon: Icons.height_rounded),
              StatTile(label: 'Azimuth', value: '${pos.azimuth.round()}°', sub: _azName(pos.azimuth), accent: AppColors.cyan, icon: Icons.explore_outlined),
              StatTile(label: 'Peak elevation', value: '${times.maxElevation.toStringAsFixed(1)}°', sub: 'solar noon ${fmtHM(times.solarNoon, lng)}', accent: AppColors.green),
              StatTile(label: 'Shadow ratio', value: pos.elevation > 0.5 ? '1 : ${(1 / math.tan(pos.elevation * deg2rad)).toStringAsFixed(1)}' : '—', sub: 'shadow length per 1 m object', accent: AppColors.muted),
            ]),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Sun times',
            icon: Icons.schedule_rounded,
            accent: AppColors.cyan,
            subtitle: 'Local solar time at the chosen location',
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(label: 'Sunrise', value: fmtHM(times.sunrise, lng), sub: riseAz != null ? 'azimuth ${riseAz.round()}°' : '—', accent: AppColors.amber, icon: Icons.wb_twilight_rounded),
                  StatTile(label: 'Sunset', value: fmtHM(times.sunset, lng), sub: setAz != null ? 'azimuth ${setAz.round()}°' : '—', accent: AppColors.orange, icon: Icons.wb_twilight_rounded),
                  StatTile(label: 'Solar noon', value: fmtHM(times.solarNoon, lng), sub: 'sun due south / north', accent: AppColors.amber, icon: Icons.light_mode_rounded),
                  StatTile(label: 'Day length', value: fmtDur(times.dayLength), sub: 'sunrise → sunset', accent: AppColors.green, icon: Icons.hourglass_bottom_rounded),
                ]),
                const SizedBox(height: 12),
                _row('Golden hour AM', times.goldenMorningStart, times.goldenMorningEnd, lng, AppColors.amber),
                _row('Golden hour PM', times.goldenEveningStart, times.goldenEveningEnd, lng, AppColors.amber),
                _row('Blue hour AM', times.civilDawn, times.goldenMorningStart, lng, AppColors.blue),
                _row('Blue hour PM', times.goldenEveningEnd, times.civilDusk, lng, AppColors.blue),
                const Divider(color: AppColors.border, height: 20),
                _row('Civil twilight', times.civilDawn, times.civilDusk, lng, AppColors.muted),
                _row('Nautical twilight', times.nauticalDawn, times.nauticalDusk, lng, AppColors.muted),
                _row('Astronomical twilight', times.astroDawn, times.astroDusk, lng, AppColors.violet),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Golden hour: sun between −4° and +6° · Blue hour: sun between −6° and −4° · Civil twilight: sun 0° to −6° · Nautical: −6° to −12° · Astronomical: −12° to −18°. Computed with NOAA solar algorithms, 100% offline.',
          ),
        ],
      ),
    );
  }

  Widget _row(String label, DateTime? start, DateTime? end, double lng, Color color) {
    final dur = (start != null && end != null) ? end.difference(start) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(width: 3, height: 28, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                if (dur != null)
                  Text('duration ${fmtDur(dur)}', style: const TextStyle(fontSize: 9.5, color: AppColors.muted)),
              ],
            ),
          ),
          Text('${fmtHM(start, lng)}  →  ${fmtHM(end, lng)}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  String _azName(double az) {
    const names = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    return names[((az / 22.5).round()) % 16];
  }
}
