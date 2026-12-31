import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import '../../core/services/live_photo_capture_io.dart' as capture;
import '../../core/services/photo_data.dart';
import 'camera_driver_base.dart';

/// The in-app camera is available on phones/tablets only. Windows, macOS and
/// Linux compile this file but hide every camera entry point.
bool get inAppCameraSupported {
  try {
    return Platform.isAndroid || Platform.isIOS;
  } catch (_) {
    return false;
  }
}

CameraDriver createInAppCameraDriver() => _IoCameraDriver();

class _IoCameraDriver extends CameraDriver {
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  CameraController? _controller;
  CameraMode _mode = CameraMode.photo;
  int _flash = 0;
  bool _starting = false;
  bool _ready = false;
  String? _error;
  bool _closed = false;
  bool _opened = false;
  bool _suspended = false;
  int _generation = 0;

  @override
  CameraMode get mode => _mode;

  @override
  bool get starting => _starting;

  @override
  bool get ready => _ready;

  @override
  String? get error => _error;

  @override
  int get flashMode => _flash;

  @override
  bool get isFront =>
      _cameraIndex >= 0 &&
      _cameraIndex < _cameras.length &&
      _cameras[_cameraIndex].lensDirection == CameraLensDirection.front;

  @override
  bool get canSwitch => _cameras.length > 1;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  Future<void> open({required CameraMode mode}) async {
    if (_closed) return;
    _opened = true;
    _suspended = false;
    _mode = mode;
    await _start();
  }

  Future<void> _start({bool? preferFront}) async {
    if (_closed) return;
    final gen = ++_generation;
    _starting = true;
    _ready = false;
    _error = null;
    _notify();

    final old = _controller;
    _controller = null;
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
    if (_closed || gen != _generation) return;

    CameraController? next;
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_closed || gen != _generation) return;
      if (_cameras.isEmpty) {
        throw CameraException('noCamera', 'No cameras available');
      }
      if (preferFront != null) {
        final wanted = preferFront ? CameraLensDirection.front : CameraLensDirection.back;
        final idx = _cameras.indexWhere((c) => c.lensDirection == wanted);
        if (idx >= 0) _cameraIndex = idx;
      }
      _cameraIndex = _cameraIndex.clamp(0, _cameras.length - 1);
      // Live bursts shoot faster at 720p; classic stills use the highest
      // resolution the camera offers (the viewfinder adapts automatically).
      final preset = _mode == CameraMode.live ? ResolutionPreset.high : ResolutionPreset.max;
      final ctrl = CameraController(
        _cameras[_cameraIndex],
        preset,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      next = ctrl;
      await ctrl.initialize();
      if (_closed || gen != _generation) {
        try {
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      try {
        await ctrl.setFlashMode(
          _flash == 0 ? FlashMode.off : (_flash == 1 ? FlashMode.auto : FlashMode.always),
        );
      } catch (_) {}
      if (_closed || gen != _generation) {
        try {
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      _controller = ctrl;
      _starting = false;
      _ready = true;
      _error = null;
      _notify();
    } catch (e) {
      if (next != null && !identical(next, _controller)) {
        try {
          await next.dispose();
        } catch (_) {}
      }
      if (_closed || gen != _generation) return;
      _controller = null;
      _starting = false;
      _ready = false;
      _error = _describe(e);
      _notify();
    }
  }

  String _describe(Object e) {
    if (e is CameraException) {
      switch (e.code) {
        case 'CameraAccessDenied':
        case 'CameraAccessDeniedWithoutPrompt':
        case 'CameraAccessRestricted':
          return 'Camera permission is required. Allow camera access in Settings and try again.';
        case 'noCamera':
        case 'cameraNotFound':
          return 'No camera was found on this device.';
      }
    }
    final s = e.toString();
    if (s.contains('CameraAccessDenied') || s.toLowerCase().contains('permission')) {
      return 'Camera permission is required. Allow camera access in Settings and try again.';
    }
    return 'Camera unavailable';
  }

  @override
  Future<void> switchMode(CameraMode mode) async {
    if (_closed || _mode == mode) return;
    _mode = mode;
    _notify();
    if (!_opened || _suspended) return;
    if (_controller == null && _error != null) {
      // Retry from an error state with the new mode.
      await _start();
      return;
    }
    // Resolution differs between stills and Live bursts, so reopen the lens.
    await _start();
  }

  @override
  Future<void> switchCamera() async {
    if (_closed || _suspended || _cameras.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    _notify();
    await _start();
  }

  @override
  Future<void> cycleFlash() async {
    if (_closed) return;
    _flash = (_flash + 1) % 3;
    _notify();
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      await c.setFlashMode(
        _flash == 0 ? FlashMode.off : (_flash == 1 ? FlashMode.auto : FlashMode.always),
      );
    } catch (_) {}
  }

  @override
  Widget buildPreview(BuildContext context) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(color: Color(0xFF000000));
    }
    final size = c.value.previewSize;
    final landscape = MediaQuery.of(context).orientation == Orientation.landscape;
    final w = landscape ? (size?.width ?? 1280) : (size?.height ?? 720);
    final h = landscape ? (size?.height ?? 720) : (size?.width ?? 1280);
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: w,
          height: h,
          child: CameraPreview(c),
        ),
      ),
    );
  }

  @override
  Future<PhotoData?> captureStill() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return null;
    return capture.captureStillWithController(c);
  }

  @override
  Future<PhotoData?> captureLive({void Function(int frames)? onProgress}) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return null;
    return capture.captureLiveWithController(c, onProgress: onProgress);
  }

  @override
  Future<void> suspend() async {
    if (!_opened || _closed || _suspended) return;
    _suspended = true;
    _generation++;
    final old = _controller;
    _controller = null;
    _ready = false;
    _starting = false;
    _notify();
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
  }

  @override
  Future<void> resume() async {
    if (!_opened || _closed || !_suspended) return;
    _suspended = false;
    await _start();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _generation++;
    final old = _controller;
    _controller = null;
    _ready = false;
    _starting = false;
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
  }
}
