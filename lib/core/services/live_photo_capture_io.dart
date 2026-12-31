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

String _two(int v) => v.toString().padLeft(2, '0');

/// Timestamped JPEG file name for an in-app camera capture, e.g.
/// `Live 20261231_091530.jpg` or `Photo 20261231_091530.jpg`.
String captureFileName(String prefix) {
  final t = DateTime.now();
  return '$prefix ${t.year}${_two(t.month)}${_two(t.day)}_'
      '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.jpg';
}

List<Uint8List> _motionFramesSync(List<Uint8List> frames) {
  final out = <Uint8List>[];
  for (final frame in frames) {
    try {
      final decoded = img.decodeImage(frame);
      if (decoded == null) continue;
      final resized = img.copyResize(
        decoded,
        width: decoded.width >= decoded.height ? 720 : null,
        height: decoded.height > decoded.width ? 720 : null,
        interpolation: img.Interpolation.average,
      );
      out.add(img.encodeJpg(resized, quality: 72));
    } catch (_) {}
  }
  return out;
}

Future<List<Uint8List>> _motionFrames(List<Uint8List> frames) async {
  try {
    final out = await compute(_motionFramesSync, frames);
    if (out.isNotEmpty) return out;
  } catch (_) {}
  try {
    return _motionFramesSync(frames);
  } catch (_) {
    return const [];
  }
}

/// Takes a single full-quality still with an already-initialized controller.
/// The result is an ordinary still (no motion frames).
Future<PhotoData?> captureStillWithController(CameraController ctrl) async {
  try {
    final shot = await ctrl.takePicture();
    final bytes = await shot.readAsBytes();
    if (bytes.isEmpty) return null;
    return PhotoData(bytes: bytes, name: captureFileName('Photo'));
  } catch (_) {
    return null;
  }
}

/// Records a Live Photo with an already-initialized controller: a burst of
/// stills over roughly three seconds. The middle full-resolution still becomes
/// the photo used by every editing tool, and downscaled JPEG frames become the
/// motion clip the timeline edits and the GIF export plays. The format is JPEG
/// in every case (there is no video file involved).
Future<PhotoData?> captureLiveWithController(
  CameraController ctrl, {
  void Function(int frames)? onProgress,
}) async {
  try {
    final frames = <Uint8List>[];
    final sw = Stopwatch()..start();
    while (frames.length < 7 && sw.elapsedMilliseconds < 3800) {
      try {
        final shot = await ctrl.takePicture();
        final bytes = await shot.readAsBytes();
        if (bytes.isNotEmpty) {
          frames.add(bytes);
          onProgress?.call(frames.length);
        }
      } catch (_) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 140));
    }
    if (frames.isEmpty) return null;

    final motion = await _motionFrames(frames);

    // The middle frame is the natural "key photo" of the moment.
    final key = frames[frames.length ~/ 2];
    return PhotoData(
      bytes: key,
      name: captureFileName('Live'),
      motion: motion.length > 1 ? motion : const [],
    );
  } catch (_) {
    return null;
  }
}

/// Headless Live Photo capture (no viewfinder): prints a burst using the front
/// camera and returns the still + motion frames. Kept for callers that only
/// need a quick capture; the in-app camera uses [captureLiveWithController]
/// with a live preview instead.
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
    return await captureLiveWithController(ctrl);
  } catch (_) {
    return null;
  } finally {
    try {
      await ctrl?.dispose();
    } catch (_) {}
  }
}
