import 'package:flutter/material.dart';

import '../../../core/services/sensor_service.dart';
import '../../../core/services/sensor_types.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class PhotoSpot {
  final String name;
  final double lat, lng;
  const PhotoSpot(this.name, this.lat, this.lng);
}

/// Famous dark-sky & landscape photography locations built into the app.
const List<PhotoSpot> photoSpots = [
  PhotoSpot('Dolomites, Italy', 46.4102, 11.8440),
  PhotoSpot('Lofoten, Norway', 68.2094, 13.6106),
  PhotoSpot('Kirkjufell, Iceland', 64.9417, -23.3064),
  PhotoSpot('Yosemite, USA', 37.7456, -119.5936),
  PhotoSpot('Big Bend, Texas', 29.2498, -103.2502),
  PhotoSpot('Atacama Desert, Chile', -23.0, -67.75),
  PhotoSpot('Tuscany, Italy', 43.3188, 11.3308),
  PhotoSpot('Zermatt, Swiss Alps', 46.0207, 7.7491),
  PhotoSpot('Isle of Skye, Scotland', 57.2736, -6.2155),
  PhotoSpot('Mount Fuji, Japan', 35.3606, 138.7274),
  PhotoSpot('Banff, Canada', 51.1784, -115.5708),
  PhotoSpot('Torres del Paine, Chile', -50.9423, -73.4068),
  PhotoSpot('Uluru, Australia', -25.3444, 131.0369),
  PhotoSpot('Etosha, Namibia', -18.8556, 16.3293),
  PhotoSpot('La Palma, Canary Islands', 28.6798, -17.8514),
  PhotoSpot('Mauna Kea, Hawaii', 19.8207, -155.4681),
  PhotoSpot('Cape Town, South Africa', -33.9249, 18.4241),
  PhotoSpot('Sydney, Australia', -33.8688, 151.2093),
  PhotoSpot('Kyoto, Japan', 35.0116, 135.7681),
  PhotoSpot('New York, USA', 40.7128, -74.0060),
];

const UserLocation defaultLocation = UserLocation(46.4102, 11.8440, label: 'Dolomites, Italy');

String fmtLatLng(double lat, double lng) {
  final ns = lat >= 0 ? 'N' : 'S';
  final ew = lng >= 0 ? 'E' : 'W';
  return '${lat.abs().toStringAsFixed(3)}°$ns  ${lng.abs().toStringAsFixed(3)}°$ew';
}

String _nameFromCoords(double lat, double lng) {
  // If the coordinate matches a known photo spot, use its name.
  for (final s in photoSpots) {
    if ((s.lat - lat).abs() < 0.02 && (s.lng - lng).abs() < 0.02) return s.name;
  }
  return fmtLatLng(lat, lng);
}

/// Dialog to choose from famous photo spots or enter exact coordinates.
Future<UserLocation?> showLocationPickerDialog(BuildContext context, UserLocation current) async {
  final saved = LocalStore.getJsonList(LocalStore.kSavedLocations);
  final latCtrl = TextEditingController(text: current.lat.toStringAsFixed(4));
  final lngCtrl = TextEditingController(text: current.lng.toStringAsFixed(4));
  final result = await showDialog<UserLocation>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Choose location', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        contentPadding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: AppField(label: 'Latitude', controller: latCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true))),
                    const SizedBox(width: 10),
                    Expanded(child: AppField(label: 'Longitude', controller: lngCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true))),
                  ],
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: 'Apply coordinates',
                  icon: Icons.my_location_rounded,
                  small: true,
                  onPressed: () {
                    final lat = double.tryParse(latCtrl.text.replaceAll(',', '.'));
                    final lng = double.tryParse(lngCtrl.text.replaceAll(',', '.'));
                    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
                      showToast(ctx, 'Enter a valid latitude (-90..90) and longitude (-180..180)');
                      return;
                    }
                    Navigator.of(ctx).pop(UserLocation(lat, lng, label: _nameFromCoords(lat, lng)));
                  },
                ),
                if (saved.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('SAVED LOCATIONS', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in saved)
                        ActionChip(
                          label: Text('${s['name']}', style: const TextStyle(fontSize: 11.5)),
                          backgroundColor: AppColors.cardAlt,
                          side: const BorderSide(color: AppColors.border),
                          onPressed: () => Navigator.of(ctx).pop(UserLocation(
                            (s['lat'] as num).toDouble(),
                            (s['lng'] as num).toDouble(),
                            label: '${s['name']}',
                          )),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                const Text('PHOTO SPOTS (NO API KEYS)', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in photoSpots)
                      ActionChip(
                        label: Text(s.name, style: const TextStyle(fontSize: 11.5)),
                        backgroundColor: AppColors.cardAlt,
                        side: const BorderSide(color: AppColors.border),
                        onPressed: () => Navigator.of(ctx).pop(UserLocation(s.lat, s.lng, label: s.name)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel', style: TextStyle(color: AppColors.muted))),
        ],
      );
    },
  );
  latCtrl.dispose();
  lngCtrl.dispose();
  return result;
}

/// Row showing the active location with GPS, edit and save actions.
class LocationBar extends StatelessWidget {
  final UserLocation location;
  final ValueChanged<UserLocation> onChanged;
  final bool showSave;
  const LocationBar({super.key, required this.location, required this.onChanged, this.showSave = true});

  Future<void> _gps(BuildContext context) async {
    showToast(context, 'Locating…');
    final loc = await SensorService.getLocation();
    if (!context.mounted) return;
    if (loc != null) {
      onChanged(UserLocation(loc.lat, loc.lng, label: loc.label));
      showToast(context, 'GPS location updated');
    } else {
      showToast(context, SensorService.liveSensorsAvailable
          ? 'GPS unavailable — check permissions or enter coordinates manually'
          : 'Web preview uses manual locations — tap edit to choose a spot');
    }
  }

  Future<void> _save(BuildContext context) async {
    final ctrl = TextEditingController(text: location.label);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save location', style: TextStyle(fontSize: 16)),
        content: AppField(label: 'Name', controller: ctrl, hint: 'e.g. My secret overlook'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: AppColors.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save', style: TextStyle(color: AppColors.amber))),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    await LocalStore.addToList(LocalStore.kSavedLocations, {
      'name': name,
      'lat': location.lat,
      'lng': location.lng,
    });
    if (context.mounted) showToast(context, 'Saved "$name" to Saved & Presets');
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.location_on_rounded, size: 18, color: AppColors.cyan),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(location.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                Text(fmtLatLng(location.lat, location.lng),
                    style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Use GPS',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.gps_fixed_rounded, size: 19, color: AppColors.cyan),
            onPressed: () => _gps(context),
          ),
          IconButton(
            tooltip: 'Change location',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_location_alt_outlined, size: 19, color: AppColors.text),
            onPressed: () async {
              final r = await showLocationPickerDialog(context, location);
              if (r != null) onChanged(r);
            },
          ),
          if (showSave)
            IconButton(
              tooltip: 'Save location',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.bookmark_add_outlined, size: 19, color: AppColors.amber),
              onPressed: () => _save(context),
            ),
        ],
      ),
    );
  }
}

/// Date navigation with quick jump buttons and calendar picker.
class DateBar extends StatelessWidget {
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  const DateBar({super.key, required this.date, required this.onChanged});

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (ctx, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(primary: AppColors.amber, surface: AppColors.card),
        ),
        child: child!,
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_left_rounded, color: AppColors.text),
            onPressed: () => onChanged(date.subtract(const Duration(days: 1))),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _pick(context),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Text('${_days[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]} ${date.year}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const Text('Tap to open calendar',
                        style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_right_rounded, color: AppColors.text),
            onPressed: () => onChanged(date.add(const Duration(days: 1))),
          ),
          GhostButton(label: 'Today', small: true, onPressed: () => onChanged(DateTime.now())),
        ],
      ),
    );
  }
}

/// Slider for local solar time (0..1439 minutes) with label.
class TimeSliderBar extends StatelessWidget {
  final int minutes;
  final ValueChanged<int> onChanged;
  final String label;
  final VoidCallback? onNow;
  const TimeSliderBar({
    super.key,
    required this.minutes,
    required this.onChanged,
    this.label = 'Local solar time',
    this.onNow,
  });

  @override
  Widget build(BuildContext context) {
    final h = minutes ~/ 60, m = minutes % 60;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ),
              if (onNow != null)
                GestureDetector(
                  onTap: onNow,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 10),
                    child: Text('Now', style: TextStyle(fontSize: 11.5, color: AppColors.cyan, fontWeight: FontWeight.w700)),
                  ),
                ),
              Text('${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.amber, fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
          Slider(
            value: minutes.clamp(0, 1439).toDouble(),
            min: 0,
            max: 1439,
            onChanged: (v) => onChanged(v.round()),
          ),
        ],
      ),
    );
  }
}
