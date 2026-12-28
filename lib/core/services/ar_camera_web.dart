import 'package:flutter/widgets.dart';

/// Web has no camera preview wired into the AR overlays: the AR screens render
/// their own simulated 360° viewfinder and pass it as [fallback].
Widget arCameraOrFallback({required Widget fallback}) => fallback;
