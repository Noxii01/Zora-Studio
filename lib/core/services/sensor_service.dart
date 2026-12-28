import 'dart:async';

import 'sensor_platform_io.dart' if (dart.library.js_interop) 'sensor_platform_web.dart'
    as platform;
import 'sensor_types.dart';

/// Unified sensor access. Native builds use real magnetometer / accelerometer
/// and GPS; Web reports `liveSensorsAvailable == false` so AR screens switch to
/// their touch-controlled simulated viewfinder.
class SensorService {
  SensorService._();

  static bool get liveSensorsAvailable => platform.hasLiveSensors;

  static Stream<double> headingDegrees() {
    try {
      return platform.headingStream();
    } catch (_) {
      return const Stream<double>.empty();
    }
  }

  static Stream<double> pitchDegrees() {
    try {
      return platform.pitchStream();
    } catch (_) {
      return const Stream<double>.empty();
    }
  }

  static Future<UserLocation?> getLocation() async {
    try {
      return await platform.getCurrentLocation();
    } catch (_) {
      return null;
    }
  }
}
