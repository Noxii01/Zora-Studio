import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'sensor_types.dart';

/// Under `flutter test` the platform plugins are not registered, and the
/// sensors_plus channel throws asynchronously on listen. Report sensors as
/// unavailable there so tools fall back to their manual controls.
final bool hasLiveSensors = Platform.environment['FLUTTER_TEST'] != 'true';

Stream<double> headingStream() {
  try {
    return magnetometerEventStream().map((e) {
      // Device flat, top pointing away from user: heading clockwise from magnetic north.
      final h = math.atan2(e.y, e.x) * 180 / math.pi;
      return (h + 360) % 360;
    });
  } catch (_) {
    return const Stream<double>.empty();
  }
}

Stream<double> pitchStream() {
  try {
    return accelerometerEventStream().map((e) {
      // Tilt of the top of the phone above horizontal.
      final p = math.atan2(-e.y, math.sqrt(e.x * e.x + e.z * e.z)) * 180 / math.pi;
      return p;
    });
  } catch (_) {
    return const Stream<double>.empty();
  }
}

Future<UserLocation?> getCurrentLocation() async {
  try {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 8),
      ),
    );
    return UserLocation(pos.latitude, pos.longitude, label: 'GPS location');
  } catch (_) {
    return null;
  }
}
