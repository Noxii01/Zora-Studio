import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';
import '../widgets/sky_painters.dart';

class MeteorShowersTool extends StatefulWidget {
  const MeteorShowersTool({super.key});
  @override
  State<MeteorShowersTool> createState() => _MeteorShowersToolState();
}

class _MeteorShowersToolState extends State<MeteorShowersTool> {
  UserLocation _loc = defaultLocation;
  late int _year = DateTime.now().year;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final items = meteorShowers.map((s) {
      final peakUtc = DateTime.utc(_year, s.peakMonth, s.peakDay, 0, 0);
      final illum = moonIllumination(peakUtc);
      final age = moonAge(peakUtc);
      // radiant altitude at 02:00 local solar time on peak night
      final observeUtc = solarDayStart(_year, s.peakMonth, s.peakDay, _loc.lng).add(const Duration(hours: 2));
      final radiant = radecToHorizontal(s.radiantRa, s.radiantDec, observeUtc, _loc.lat, _loc.lng);
      final moonAtObs = moonPosition(observeUtc, _loc.lat, _loc.lng);
      final moonPenalty = moonAtObs.elevation > 0 ? illum : illum * 0.25;
      final altFactor = (radiant.elevation.clamp(0.0, 90.0) / 35.0).clamp(0.0, 1.0);
      final score = s.zhr * (1 - moonPenalty * 0.85) * (0.25 + 0.75 * altFactor);
      return _ShowerInfo(s, peakUtc, illum, age, radiant, moonAtObs, score);
    }).toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    return ToolScaffold(
      title: 'Meteor Showers',
      subtitle: 'Annual shower calendar with peak-night moon & radiant math',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocationBar(location: _loc, onChanged: (l) => setState(() => _loc = l)),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => setState(() => _year--),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text('$_year · peak night conditions', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      const Text('sorted by expected quality for your location', style: TextStyle(fontSize: 10, color: AppColors.muted)),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => setState(() => _year++),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final info in items) _ShowerCard(info: info, months: _months, lng: _loc.lng),
          const SizedBox(height: 4),
          const InfoBanner(
            'ZHR (zenith hourly rate) is the ideal rate with the radiant overhead under a dark sky. Moon illumination on the exact peak night, the Moon\'s altitude at 02:00, and your radiant altitude all reduce the real count you will see.',
          ),
        ],
      ),
    );
  }
}

class _ShowerInfo {
  final MeteorShower s;
  final DateTime peakUtc;
  final double illum, age, score;
  final HorizontalPos radiant;
  final MoonPos moon;
  _ShowerInfo(this.s, this.peakUtc, this.illum, this.age, this.radiant, this.moon, this.score);
}

class _ShowerCard extends StatelessWidget {
  final _ShowerInfo info;
  final List<String> months;
  final double lng;
  const _ShowerCard({required this.info, required this.months, required this.lng});

  @override
  Widget build(BuildContext context) {
    final s = info.s;
    final quality = info.score >= 40
        ? 'EXCELLENT'
        : info.score >= 18
            ? 'GOOD'
            : info.score >= 6
                ? 'FAIR'
                : 'POOR';
    final qColor = info.score >= 40
        ? AppColors.green
        : info.score >= 18
            ? AppColors.cyan
            : info.score >= 6
                ? AppColors.amber
                : AppColors.red;
    final localDate = DateTime(info.peakUtc.year, s.peakMonth, s.peakDay);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: qColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: qColor.withValues(alpha: 0.35)),
                  ),
                  child: Icon(Icons.flare_rounded, color: qColor, size: 22),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      Text('Peak ${localDate.day} ${months[localDate.month - 1]} · ZHR ${s.zhr}/hr · ${s.velocity.round()} km/s',
                          style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TinyTag(quality, color: qColor),
                    const SizedBox(height: 4),
                    Text('score ${info.score.round()}', style: const TextStyle(fontSize: 9.5, color: AppColors.muted)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _kv('Radiant', '${s.radiant} (RA ${s.radiantRa.round()}° Dec ${s.radiantDec.round()}°)'),
                      _kv('Active window', s.active),
                      _kv('Parent body', s.parent),
                      _kv('Radiant altitude @ 02:00', '${info.radiant.elevation.toStringAsFixed(0)}° · Moon ${info.moon.elevation.toStringAsFixed(0)}° alt', valueColor: info.radiant.elevation > 10 ? AppColors.cyan : AppColors.red),
                      _kv('Moon at peak', '${(info.illum * 100).round()}% illuminated · age ${info.age.toStringAsFixed(1)} d', valueColor: info.illum < 0.35 ? AppColors.green : (info.illum < 0.7 ? AppColors.amber : AppColors.red)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  children: [
                    MoonPhaseIcon(phaseCycle: info.age / 29.53, size: 34),
                    const SizedBox(height: 4),
                    const Text('moon', style: TextStyle(fontSize: 8.5, color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(6)),
                      child: Text(formatPeakLocal(info.peakUtc, lng), style: const TextStyle(fontSize: 9.5, color: AppColors.muted, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (info.score / 110).clamp(0.03, 1.0),
                minHeight: 5,
                backgroundColor: AppColors.cardAlt,
                valueColor: AlwaysStoppedAnimation<Color>(qColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String formatPeakLocal(DateTime utc, double lng) {
    final l = localSolarTime(utc, lng);
    return '${l.day} ${months[l.month - 1]} 00:00';
  }

  Widget _kv(String k, String v, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text.rich(TextSpan(children: [
        TextSpan(text: '$k  ', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        TextSpan(text: v, style: TextStyle(fontSize: 11.5, color: valueColor ?? AppColors.text, fontWeight: FontWeight.w600)),
      ])),
    );
  }
}
