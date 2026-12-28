import 'dart:async';

import 'sensor_types.dart';

/// On Web live magnetometer / GPS hardware is not used: the AR tools fall back
/// to a simulated interactive compass & sky dome that can be driven by touch.
const bool hasLiveSensors = false;

Stream<double> headingStream() => const Stream<double>.empty();

Stream<double> pitchStream() => const Stream<double>.empty();

Future<UserLocation?> getCurrentLocation() async => null;
