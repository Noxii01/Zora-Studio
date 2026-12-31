import 'package:flutter/widgets.dart';

import '../../core/services/photo_data.dart';
import 'camera_driver_base.dart';

/// Web/desktop have no in-app viewfinder camera (the camera plugin is mobile
/// only, and the PC app hides every camera entry point there).
bool get inAppCameraSupported => false;

CameraDriver createInAppCameraDriver() => _StubCameraDriver();

class _StubCameraDriver extends CameraDriver {
  CameraMode _mode = CameraMode.photo;
  String? _error;
  bool _starting = false;
  bool _closed = false;

  @override
  CameraMode get mode => _mode;

  @override
  bool get starting => _starting;

  @override
  bool get ready => false;

  @override
  String? get error => _error;

  @override
  bool get isFront => false;

  @override
  bool get canSwitch => false;

  @override
  int get flashMode => 0;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  Widget buildPreview(BuildContext context) => const ColoredBox(color: Color(0xFF000000));

  @override
  Future<void> open({required CameraMode mode}) async {
    if (_closed) return;
    _mode = mode;
    _starting = false;
    _error = 'Camera is not available on this device.';
    _notify();
  }

  @override
  Future<void> switchMode(CameraMode mode) async {
    _mode = mode;
    _notify();
  }

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> cycleFlash() async {}

  @override
  Future<PhotoData?> captureStill() async => null;

  @override
  Future<PhotoData?> captureLive({void Function(int frames)? onProgress}) async => null;

  @override
  Future<void> suspend() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> close() async {
    _closed = true;
  }
}
