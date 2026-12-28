import 'photo_data.dart';

/// Desktop and tests have no live capture (the camera plugin is phone-only).
bool get liveCaptureSupported => false;

Future<PhotoData?> captureLivePhoto() async => null;
