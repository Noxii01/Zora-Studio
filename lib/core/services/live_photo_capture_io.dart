import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'photo_data.dart';

/// Live Photo capture is available on phones only (Android / iOS). Windows,
/// macOS and Linux builds compile this file but report it as unsupported.
bool get liveCaptureSupported {
  try {
    return Platform.isAndroid || Platform.isIOS;
  } catch (_) {
    return false;
  }
}

Uint8List? _motionFrameJob(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final resized = img.copyResize(
      decoded,
      width: decoded.width >= decoded.height ? 720 : null,
      height: decoded.height > decoded.width ? 720 : null,
      interpolation: img.Interpolation.average,
    );
    return img.encodeJpg(resized, quality: 72);
  } catch (_) {
    return null;
  }
}

class _CapturedFrame {
  final Uint8List full;
  final int atMs;
  const _CapturedFrame(this.full, this.atMs);
}

/// Records a Live Photo: captures a burst of stills over roughly three
/// seconds. The sharpest/middle full-resolution still becomes the photo used
/// by every editing tool, and downscaled frames become the motion clip that
/// plays when the Live Photo is pressed in My Photos.
Future<PhotoData?> captureLivePhoto() async {
  if (!liveCaptureSupported) return null;
  CameraController? ctrl;
  try {
    final cams = await availableCameras();
    if (cams.isEmpty) return null;
    final cam = cams.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => cams.first,
    );
    ctrl = CameraController(cam, ResolutionPreset.high, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
    await ctrl.initialize();
    // Let auto-exposure and focus settle before the burst starts.
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final frames = <_CapturedFrame>[];
    final sw = Stopwatch()..start();
    while (frames.length < 7 && sw.elapsedMilliseconds < 3800) {
      try {
        final shot = await ctrl.takePicture();
        final bytes = await shot.readAsBytes();
        if (bytes.isNotEmpty) frames.add(_CapturedFrame(bytes, sw.elapsedMilliseconds));
      } catch (_) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 140));
    }
    if (frames.isEmpty) return null;

    final motion = <Uint8List>[];
    for (final f in frames) {
      try {
        final t = await compute(_motionFrameJob, f.full);
        if (t != null) motion.add(t);
      } catch (_) {}
    }

    // The middle frame is the natural "key photo" of the moment.
    final key = frames[frames.length ~/ 2];
    final stamp = DateTime.now();
    final name = 'Live ${stamp.year}${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')}_'
        '${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}${stamp.second.toString().padLeft(2, '0')}.jpg';
    return PhotoData(
      bytes: key.full,
      name: name,
      motion: motion.length > 1 ? motion : const [],
    );
  } catch (_) {
    return null;
  } finally {
    try {
      await ctrl?.dispose();
    } catch (_) {}
  }
}
