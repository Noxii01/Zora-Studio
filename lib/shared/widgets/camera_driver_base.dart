import 'package:flutter/widgets.dart';

import '../../core/services/photo_data.dart';

/// What the in-app camera shutter shoots.
/// * [photo] — one classic still JPEG.
/// * [live] — a Live Photo: one key still plus a short burst of JPEG motion
///   frames (saved in My Photos as a Live Photo; no video file is created).
enum CameraMode { photo, live }

/// Backend behind the in-app camera viewfinder. The IO implementation owns a
/// `CameraController`; tests swap in a fake driver.
abstract class CameraDriver extends ChangeNotifier {
  /// Selected shooting mode.
  CameraMode get mode;

  /// True while the camera is opening or re-initializing after a mode or lens
  /// switch.
  bool get starting;

  /// True when the preview is running and captures can be taken.
  bool get ready;

  /// Translation key describing why the camera could not start, or null.
  String? get error;

  /// True when the front lens is selected.
  bool get isFront;

  /// True when the device has more than one lens to switch between.
  bool get canSwitch;

  /// Flash mode: 0 = off, 1 = auto, 2 = on.
  int get flashMode;

  /// The live viewfinder widget (cover-fitted `CameraPreview`).
  Widget buildPreview(BuildContext context);

  /// Starts the camera in [mode]. Safe to call again to retry after an error.
  Future<void> open({required CameraMode mode});

  /// Switches between still and Live Photo shooting.
  Future<void> switchMode(CameraMode mode);

  /// Cycles to the next available lens (back/front).
  Future<void> switchCamera();

  /// Cycles flash: off → auto → on → off.
  Future<void> cycleFlash();

  /// Takes one classic still photo.
  Future<PhotoData?> captureStill();

  /// Records a Live Photo burst. [onProgress] is called with the number of
  /// full-resolution frames captured so far.
  Future<PhotoData?> captureLive({void Function(int frames)? onProgress});

  /// Releases the camera while the app is in the background.
  Future<void> suspend();

  /// Re-opens the camera after [suspend].
  Future<void> resume();

  /// Releases the camera for good. Called when the camera screen closes.
  Future<void> close();
}
