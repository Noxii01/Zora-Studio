import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/editing/tone_processor.dart';

/// Renders the edited Live Photo timeline as an animated GIF. Every frame is
/// graded with the same [renderToneImage] pipeline as still exports (crop,
/// straighten, tone, curve, mixer, grading, masks, vignette and grain), scaled
/// to a common long edge and encoded with its own timeline duration.
Uint8List? _pcLiveGifJob(Map<String, dynamic> args) {
  final frames = (args['frames'] as List).cast<Uint8List>();
  final durations = (args['durations'] as List).cast<int>();
  if (frames.isEmpty) return null;
  final adj = ToneAdjustments.fromJson(Map<String, dynamic>.from(args['adj'] as Map));
  final longEdge = (args['longEdge'] as int? ?? 720).clamp(120, 2048);
  final encoder = img.GifEncoder(
    repeat: 0,
    numColors: 256,
    quantizerType: img.QuantizerType.octree,
    dither: img.DitherKernel.none,
  );
  int? tw;
  int? th;
  var added = 0;
  for (var i = 0; i < frames.length; i++) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(frames[i]);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) continue;
    final img.Image source = decoded;
    img.Image oriented = source;
    try {
      oriented = img.bakeOrientation(source);
    } catch (_) {}
    img.Image out;
    try {
      out = renderToneImage(oriented, adj);
    } catch (_) {
      out = oriented;
    }
    if (tw == null || th == null) {
      final long = math.max(out.width, out.height);
      final scale = long > 0 ? math.min(1.0, longEdge / long) : 1.0;
      tw = (out.width * scale).round().clamp(1, 4096);
      th = (out.height * scale).round().clamp(1, 4096);
    }
    if (out.width != tw || out.height != th) {
      out = img.copyResize(out, width: tw, height: th, interpolation: img.Interpolation.average);
    }
    final ms = i < durations.length ? durations[i].clamp(20, 2000) : 160;
    encoder.addFrame(out, duration: math.max(2, (ms / 10).round()));
    added++;
  }
  if (added == 0) return null;
  return encoder.finish();
}

/// Full offline GIF render of a Live Photo timeline (frames in playback order
/// with matching per-frame durations in milliseconds).
Future<Uint8List?> renderPcLiveGif({
  required List<Uint8List> frames,
  required List<int> durationsMs,
  required ToneAdjustments adj,
  int longEdge = 720,
}) {
  return compute(_pcLiveGifJob, <String, dynamic>{
    'frames': frames,
    'durations': durationsMs,
    'adj': adj.toJson(),
    'longEdge': longEdge,
  });
}
