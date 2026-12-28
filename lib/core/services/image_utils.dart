import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// Decode bytes into a ui.Image (works on Web & native).
Future<ui.Image> decodeUiImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

/// Reads pixel dimensions straight from a JPEG / PNG / GIF / BMP header
/// without decoding pixels. JPEG EXIF orientation is applied so the result
/// matches [decodeUiImage]'s upright frame. Returns null for unsupported or
/// damaged headers; callers then fall back to a full decode.
Size? readPhotoDimensions(Uint8List b) {
  try {
    if (b.length >= 24 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      final w = _be32(b, 16), h = _be32(b, 20);
      return (w > 0 && h > 0) ? Size(w.toDouble(), h.toDouble()) : null;
    }
    if (b.length >= 10 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
      final w = b[6] | (b[7] << 8), h = b[8] | (b[9] << 8);
      return (w > 0 && h > 0) ? Size(w.toDouble(), h.toDouble()) : null;
    }
    if (b.length >= 26 && b[0] == 0x42 && b[1] == 0x4D) {
      final w = _le32(b, 18).abs(), h = _le32(b, 22).abs();
      return (w > 0 && h > 0) ? Size(w.toDouble(), h.toDouble()) : null;
    }
    if (b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8) return _jpegDimensions(b);
    return null;
  } catch (_) {
    return null;
  }
}

int _be32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _be16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
int _le32(Uint8List b, int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

Size? _jpegDimensions(Uint8List b) {
  var i = 2;
  var w = 0, h = 0, orientation = 1;
  while (i + 4 <= b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    while (i < b.length && b[i] == 0xFF) {
      i++;
    }
    if (i >= b.length) break;
    final marker = b[i++];
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
    if (marker == 0xD9 || marker == 0xDA) break;
    if (i + 2 > b.length) break;
    final len = _be16(b, i);
    if (len < 2 || i + len > b.length) break;
    final isSof = (marker >= 0xC0 && marker <= 0xC3) ||
        (marker >= 0xC5 && marker <= 0xC7) ||
        (marker >= 0xC9 && marker <= 0xCB) ||
        (marker >= 0xCD && marker <= 0xCF);
    if (isSof && w == 0 && len >= 7) {
      h = _be16(b, i + 3);
      w = _be16(b, i + 5);
    } else if (marker == 0xE1 && len >= 8 && orientation == 1) {
      // APP1 Exif: "Exif\0\0" + TIFF header (II/MM); find Orientation (0x0112).
      var p = i + 2;
      final end = i + len;
      if (end - p >= 6 &&
          b[p] == 0x45 &&
          b[p + 1] == 0x78 &&
          b[p + 2] == 0x69 &&
          b[p + 3] == 0x66) {
        p += 6;
        if (p + 8 <= end) {
          final le = b[p] == 0x49 && b[p + 1] == 0x49;
          final be = b[p] == 0x4D && b[p + 1] == 0x4D;
          if (le || be) {
            int r16(int o) => le ? (b[o] | (b[o + 1] << 8)) : ((b[o] << 8) | b[o + 1]);
            int r32(int o) => le
                ? (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24))
                : ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]);
            final ifd = p + r32(p + 4);
            if (ifd >= p && ifd + 2 <= end) {
              final count = r16(ifd);
              for (var k = 0; k < count; k++) {
                final e = ifd + 2 + k * 12;
                if (e + 12 > end) break;
                if (r16(e) == 0x0112) {
                  final v = r16(e + 8);
                  if (v >= 1 && v <= 8) orientation = v;
                  break;
                }
              }
            }
          }
        }
      }
    }
    i += len;
  }
  if (w <= 0 || h <= 0) return null;
  return orientation >= 5 ? Size(h.toDouble(), w.toDouble()) : Size(w.toDouble(), h.toDouble());
}

class HistogramData {
  final List<int> r, g, b, luma;
  final int peak;
  const HistogramData(this.r, this.g, this.b, this.luma, this.peak);
  static const empty = HistogramData([], [], [], [], 1);
  bool get isEmpty => r.isEmpty;
}

/// Live RGB + luma histogram computed from a decoded ui.Image.
Future<HistogramData> computeHistogram(ui.Image image, {int bins = 64}) async {
  try {
    final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return HistogramData.empty;
    final px = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    final r = List<int>.filled(bins, 0);
    final g = List<int>.filled(bins, 0);
    final b = List<int>.filled(bins, 0);
    final l = List<int>.filled(bins, 0);
    final step = math.max(1, (px.length ~/ 4 / 160000).ceil()) * 4;
    for (var i = 0; i + 3 < px.length; i += step) {
      final rr = px[i], gg = px[i + 1], bb = px[i + 2];
      r[rr * bins ~/ 256]++;
      g[gg * bins ~/ 256]++;
      b[bb * bins ~/ 256]++;
      final lum = ((rr * 77 + gg * 150 + bb * 29) >> 8).clamp(0, 255);
      l[lum * bins ~/ 256]++;
    }
    var peak = 1;
    for (var i = 0; i < bins; i++) {
      peak = math.max(peak, math.max(r[i], math.max(g[i], math.max(b[i], l[i]))));
    }
    return HistogramData(r, g, b, l, peak);
  } catch (_) {
    return HistogramData.empty;
  }
}

/// Fast pure-Dart resize/crop to JPEG thumbnail bytes (used for persisted
/// grid planner tiles & preset thumbnails).
Future<Uint8List?> makeThumbJpeg(Uint8List bytes, {int maxDim = 420, int quality = 74}) async {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final resized = img.copyResize(decoded,
        width: decoded.width >= decoded.height ? maxDim : null,
        height: decoded.height > decoded.width ? maxDim : null,
        interpolation: img.Interpolation.average);
    return img.encodeJpg(resized, quality: quality);
  } catch (_) {
    return null;
  }
}

/// Average (dominant) color of a photo using pure Dart decoding.
Future<Color?> dominantColorOf(Uint8List bytes) async {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final small = img.copyResize(decoded, width: 24);
    int r = 0, g = 0, b = 0, n = 0;
    for (final p in small) {
      r += p.r.toInt();
      g += p.g.toInt();
      b += p.b.toInt();
      n++;
    }
    if (n == 0) return null;
    return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  } catch (_) {
    return null;
  }
}

/// Compute a pixel-ratio so a RepaintBoundary of [logicalSize] exports at
/// roughly [targetLongEdge] pixels (capped to keep memory sane on mobile).
double exportPixelRatio(Size logicalSize, int targetLongEdge, {double max = 5.0}) {
  final longSide = math.max(logicalSize.width, logicalSize.height);
  if (longSide <= 0) return 1;
  return (targetLongEdge / longSide).clamp(0.6, max).toDouble();
}
