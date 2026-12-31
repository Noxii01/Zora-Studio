import 'package:flutter/foundation.dart';

import 'camera_driver_base.dart';
import 'camera_driver_io.dart' if (dart.library.js_interop) 'camera_driver_stub.dart' as impl;

export 'camera_driver_base.dart';

/// True on phones/tablets where the in-app viewfinder camera is available.
/// False on Windows/macOS/Linux/Web (no mobile camera plugin there).
bool get inAppCameraSupported {
  final override = debugInAppCameraSupported;
  if (override != null) return override;
  return impl.inAppCameraSupported;
}

/// Creates the platform camera driver used by the in-app camera screen.
CameraDriver createInAppCameraDriver() {
  final factory = debugInAppCameraDriverFactory;
  if (factory != null) return factory();
  return impl.createInAppCameraDriver();
}

/// Test hooks: lets widget tests exercise the camera UI and its entry points
/// on a desktop test host.
@visibleForTesting
bool? debugInAppCameraSupported;

@visibleForTesting
CameraDriver Function()? debugInAppCameraDriverFactory;
