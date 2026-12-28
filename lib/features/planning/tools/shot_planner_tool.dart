import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/planning_widgets.dart';

class ShotPlannerTool extends StatefulWidget {
  const ShotPlannerTool({super.key});
  @override
  State<ShotPlannerTool> createState() => _ShotPlannerToolState();
}

class _ShotPlannerToolState extends State<ShotPlannerTool> {
  final MapController _map = MapController();
  UserLocation _loc = defaultLocation;
  // Subject defaults to ~2 km NE of the default camera position.
  LatLng _subject = const LatLng(46.4235, 11.8710);
  DateTime _date = DateTime.now();
  int _minute = 1020; // 17:00 local solar time, good default golden hour
  double _ridgeM = 25; // obstruction height at subject above camera

  static const _rayColors = {
    'sunrise': Color(0xFFFBBF24),
    'sunset': Color(0xFFFB923C),
    'sun': Color(0xFFFFEA9A),
    'moon': Color(0xFFCBD5E1),
    'core': Color(0xFFC4B5FD),
  };

  LatLng _dest(double lat, double lng, double bearingDeg, double km) {
    const r = 6371.0;
    final br = bearingDeg * math.pi / 180;
    final latR = lat * math.pi / 180, lngR = lng * math.pi / 180;
    final dr = km / r;
    final lat2 = math.asin(math.sin(latR) * math.cos(dr) + math.cos(latR) * math.sin(dr) * math.cos(br));
    final lng2 = lngR +
        math.atan2(math.sin(br) * math.sin(dr) * math.cos(latR), math.cos(dr) - math.sin(latR) * math.sin(lat2));
    return LatLng(lat2 * 180 / math.pi, lng2 * 180 / math.pi);
  }

  double _bearingDeg(double lat1, double lng1, double lat2, double lng2) {
    final p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
    final dl = (lng2 - lng1) * math.pi / 180;
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
    return wrap360(math.atan2(y, x) * 180 / math.pi);
  }

  double _distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
    final dp = (lat2 - lat1) * math.pi / 180, dl = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }

  double _angleDiff(double a, double b) {
    final d = wrap180(a - b).abs();
    return d > 180 ? 360 - d : d;
  }

  @override
  Widget build(BuildContext context) {
    final lng = _loc.lng, lat = _loc.lat;
    final dayStart = solarDayStart(_date.year, _date.month, _date.day, lng);
    final utc = dayStart.add(Duration(minutes: _minute));
    final sun = solarPosition(utc, lat, lng);
    final moon = moonPosition(utc, lat, lng);
    final core = galacticCore(utc, lat, lng);
    final times = computeSunTimes(_date, lat, lng);
    final riseAz = times.sunrise != null ? solarPosition(times.sunrise!, lat, lng).azimuth : null;
    final setAz = times.sunset != null ? solarPosition(times.sunset!, lat, lng).azimuth : null;

    final subjBearing = _bearingDeg(lat, lng, _subject.latitude, _subject.longitude);
    final distM = _distanceKm(lat, lng, _subject.latitude, _subject.longitude) * 1000;
    final ridgeAngle = distM <= 1 ? 0.0 : math.atan(_ridgeM / distM) * 180 / math.pi;
    final sunDiff = _angleDiff(sun.azimuth, subjBearing);
    final moonDiff = _angleDiff(moon.azimuth, subjBearing);
    final coreDiff = _angleDiff(core.pos.azimuth, subjBearing);

    double? minuteOf(DateTime? t) {
      if (t == null) return null;
      final l = localSolarTime(t, lng);
      return (l.hour * 60 + l.minute).toDouble();
    }

    // --- rays on map
    final rays = <Polyline>[];
    void addRay(Color color, double az, {double km = 9}) {
      rays.add(Polyline(
        points: [LatLng(lat, lng), _dest(lat, lng, az, km)],
        strokeWidth: 3,
        color: color,
      ));
    }

    if (riseAz != null) addRay(_rayColors['sunrise']!, riseAz, km: 7);
    if (setAz != null) addRay(_rayColors['sunset']!, setAz, km: 7);
    addRay(_rayColors['sun']!, sun.azimuth, km: 9.5);
    addRay(_rayColors['moon']!, moon.azimuth, km: 8.2);
    addRay(_rayColors['core']!, core.pos.azimuth, km: 10.5);
    // camera -> subject line
    rays.add(Polyline(
      points: [LatLng(lat, lng), _subject],
      strokeWidth: 2.6,
      color: AppColors.cyan,
    ));

    final markers = <Marker>[
      Marker(
        point: LatLng(lat, lng),
        width: 40,
        height: 40,
        alignment: Alignment.topCenter,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.cyan.withValues(alpha: 0.25),
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.cyan, width: 2),
          ),
          child: const Icon(Icons.camera_alt_rounded, size: 18, color: AppColors.cyan),
        ),
      ),
      Marker(
        point: _subject,
        width: 40,
        height: 40,
        alignment: Alignment.topCenter,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.amber.withValues(alpha: 0.25),
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.amber, width: 2),
          ),
          child: const Icon(Icons.flag_rounded, size: 18, color: AppColors.amber),
        ),
      ),
    ];

    final upcomingEclipses = eclipseCatalog
        .where((e) => !e.dateUtc.isBefore(DateTime.utc(_date.year, _date.month, _date.day)))
        .map((e) => MapEntry(e, eclipseLocalVisibility(e, lat, lng)))
        .where((m) => m.value > 0)
        .toList()
      ..sort((a, b) => a.key.dateUtc.compareTo(b.key.dateUtc));

    return ToolScaffold(
      title: 'Shot Planner',
      subtitle: 'Map · subject bearing · sun / moon / core azimuth rays · eclipses',
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: LocationBar(
              location: _loc,
              onChanged: (l) {
                final dLat = _subject.latitude - _loc.lat;
                final dLng = _subject.longitude - _loc.lng;
                setState(() {
                  _loc = l;
                  _subject = LatLng(l.lat + dLat, l.lng + dLng);
                });
                _map.move(LatLng(l.lat, l.lng), 14);
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 320,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: LatLng(lat, lng),
                    initialZoom: 14,
                    backgroundColor: const Color(0xFF0D1117),
                    onTap: (tap, point) => setState(() => _subject = point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.zora.app',
                      // No disk tile cache: keeps the app fully offline-first
                      // (no cache directory plugin needed) and leaves no trace.
                      tileProvider: NetworkTileProvider(
                        cachingProvider: const DisabledMapCachingProvider(),
                      ),
                    ),
                    PolylineLayer(polylines: rays),
                    MarkerLayer(markers: markers),
                  ],
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xCC0B0F15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Text('Tap map to move the subject pin',
                        style: TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ray legend
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    _legend(_rayColors['sunrise']!, 'Sunrise az'),
                    _legend(_rayColors['sunset']!, 'Sunset az'),
                    _legend(_rayColors['sun']!, 'Sun @ time'),
                    _legend(_rayColors['moon']!, 'Moon @ time'),
                    _legend(_rayColors['core']!, 'Galactic core'),
                    _legend(AppColors.cyan, 'Camera → subject'),
                  ],
                ),
                const SizedBox(height: 10),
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
                const SizedBox(height: 8),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('JUMP TO A KEY MOMENT',
                          style: TextStyle(fontSize: 9.5, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (minuteOf(times.sunrise) != null)
                            _jump('Sunrise ${fmtHM(times.sunrise, lng)}', minuteOf(times.sunrise)!, AppColors.amber),
                          if (minuteOf(times.sunset) != null)
                            _jump('Sunset ${fmtHM(times.sunset, lng)}', minuteOf(times.sunset)!, AppColors.orange),
                          if (minuteOf(times.goldenEveningStart) != null)
                            _jump('Golden PM ${fmtHM(times.goldenEveningStart, lng)}', minuteOf(times.goldenEveningStart)!, AppColors.amber),
                          if (minuteOf(times.goldenMorningStart) != null)
                            _jump('Golden AM ${fmtHM(times.goldenMorningStart, lng)}', minuteOf(times.goldenMorningStart)!, AppColors.amber),
                          if (minuteOf(times.astroDusk) != null)
                            _jump('Astro dark ${fmtHM(times.astroDusk, lng)}', minuteOf(times.astroDusk)!, AppColors.violet),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Subject alignment',
                  icon: Icons.my_location_rounded,
                  subtitle: 'Drag the map and tap to reposition the subject pin',
                  accent: AppColors.cyan,
                  child: Column(
                    children: [
                      StatGrid(children: [
                        StatTile(label: 'Subject bearing', value: '${subjBearing.round()}°', sub: _bearingName(subjBearing), accent: AppColors.cyan, icon: Icons.explore_rounded),
                        StatTile(label: 'Distance to subject', value: distM >= 1000 ? '${(distM / 1000).toStringAsFixed(2)} km' : '${distM.round()} m', sub: 'as the crow flies', accent: AppColors.cyan, icon: Icons.straighten_rounded),
                        StatTile(label: 'Subject elevation angle', value: '${ridgeAngle.toStringAsFixed(1)}°', sub: 'at ${_ridgeM.round()} m obstruction height', accent: AppColors.amber, icon: Icons.terrain_rounded),
                        StatTile(label: 'Terrain clearance', value: ridgeAngle < 5 ? 'Low horizon' : (ridgeAngle < 15 ? 'Moderate ridge' : 'High obstruction'), sub: 'targets need elevation above this', accent: ridgeAngle < 15 ? AppColors.green : AppColors.red),
                      ]),
                      const SizedBox(height: 6),
                      ParamSlider(
                        label: 'Obstruction height at subject (ridge / building)',
                        value: _ridgeM,
                        min: 0,
                        max: 200,
                        divisions: 40,
                        valueText: '${_ridgeM.round()} m',
                        icon: Icons.terrain_rounded,
                        onChanged: (v) => setState(() => _ridgeM = v),
                      ),
                      const SizedBox(height: 4),
                      _alignRow('Sun', sun.azimuth, sun.elevation, sunDiff, ridgeAngle, _rayColors['sun']!),
                      _alignRow('Moon', moon.azimuth, moon.elevation, moonDiff, ridgeAngle, _rayColors['moon']!),
                      _alignRow('Galactic core', core.pos.azimuth, core.pos.elevation, coreDiff, ridgeAngle, _rayColors['core']!),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Ephemeris at ${_minute ~/ 60}:${(_minute % 60).toString().padLeft(2, '0')}',
                  icon: Icons.wb_sunny_outlined,
                  child: StatGrid(children: [
                    StatTile(label: 'Sun', value: '${sun.elevation.toStringAsFixed(1)}°', sub: 'azimuth ${sun.azimuth.round()}°', accent: sun.elevation > 0 ? AppColors.amber : AppColors.violet, icon: Icons.wb_sunny_outlined),
                    StatTile(label: 'Moon', value: '${moon.elevation.toStringAsFixed(1)}°', sub: '${moon.phaseName} · ${(moon.illumination * 100).round()}%', accent: AppColors.cyan, icon: Icons.nightlight_round),
                    StatTile(label: 'Galactic core', value: '${core.pos.elevation.toStringAsFixed(1)}°', sub: 'azimuth ${core.pos.azimuth.round()}°', accent: AppColors.violet, icon: Icons.auto_awesome_rounded),
                    StatTile(label: 'Golden hour PM', value: times.goldenEveningStart != null ? '${fmtHM(times.goldenEveningStart, lng)} → ${fmtHM(times.goldenEveningEnd, lng)}' : '—', sub: times.goldenEvening != null ? fmtDur(times.goldenEvening) : 'none today', accent: AppColors.amber, icon: Icons.wb_twilight_rounded),
                  ]),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Eclipses visible near here',
                  icon: Icons.brightness_2_outlined,
                  subtitle: 'From the built-in NASA event catalogue, filtered by local horizon',
                  accent: AppColors.violet,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (upcomingEclipses.isEmpty)
                        const Text('No catalogued eclipse is above the horizon at this location from today on.',
                            style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                      for (final entry in upcomingEclipses.take(5))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: (entry.key.kind.startsWith('Solar') ? AppColors.amber : AppColors.violet).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Icon(
                                  entry.key.kind.startsWith('Solar') ? Icons.wb_sunny_rounded : Icons.nightlight_round,
                                  size: 17,
                                  color: entry.key.kind.startsWith('Solar') ? AppColors.amber : AppColors.violet,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${entry.key.kind} · ${entry.key.dateUtc.day}/${entry.key.dateUtc.month}/${entry.key.dateUtc.year}',
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                    Text(entry.key.visibility, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                                  ],
                                ),
                              ),
                              TinyTag('${(entry.value * 100).round()}% local', color: entry.value > 0.6 ? AppColors.green : AppColors.amber),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                const InfoBanner(
                  'Rays are true azimuths from the camera pin at the selected instant: align the subject pin with the sunrise, sunset, moon or galactic-core ray to pre-visualise a composition. Map tiles need a network connection; all astro math runs offline.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        ],
      );

  Widget _jump(String label, double minute, Color color) {
    return GestureDetector(
      onTap: () => setState(() => _minute = minute.round().clamp(0, 1439)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      ),
    );
  }

  Widget _alignRow(String label, double az, double el, double diff, double ridgeAngle, Color color) {
    final aligned = diff < 8;
    final visible = el > ridgeAngle;
    final status = !visible
        ? 'Hidden below terrain'
        : aligned
            ? 'ALIGNED with subject'
            : '${diff.round()}° off subject bearing';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$label · az ${az.round()}° · alt ${el.toStringAsFixed(1)}°',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
          TinyTag(status, color: !visible ? AppColors.muted : (aligned ? AppColors.green : AppColors.amber)),
        ],
      ),
    );
  }

  String _bearingName(double az) {
    const names = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    return names[((az / 22.5).round()) % 16];
  }
}
