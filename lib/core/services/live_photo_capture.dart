import 'photo_data.dart';
import 'live_photo_capture_io.dart' if (dart.library.js_interop) 'live_photo_capture_web.dart' as impl;

/// True on phones/tablets where the in-app camera can record a Live Photo
/// (a still plus a short burst of motion frames). False on Web and desktop.
bool get liveCaptureSupported => impl.liveCaptureSupported;

/// Capture a Live Photo using the device camera. Returns null when the
/// platform or camera is unavailable.
Future<PhotoData?> captureLivePhoto() => impl.captureLivePhoto();
