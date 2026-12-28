import 'package:flutter/widgets.dart';

import 'ar_camera_io.dart' if (dart.library.js_interop) 'ar_camera_web.dart' as impl;

/// Returns a live camera preview on native iOS/Android, or [fallback] on Web.
Widget arCameraOrFallback({required Widget fallback}) {
  return impl.arCameraOrFallback(fallback: fallback);
}
