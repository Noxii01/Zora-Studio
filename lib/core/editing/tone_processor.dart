import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'tone_adjustments.dart';

/// Deep pixel pipeline for the mobile preview layers: applies the tone curve
/// (per-channel LUT) and the 8-channel HSL mixer to the source photo, returning
/// JPEG bytes. Callers keep the live ColourFilter matrix, vignette and grain
/// overlays on top, so the base adjustments are deliberately not baked in.
///
/// Runs in a background isolate on native and inline on Web (via [compute]).
Future<Uint8List?> runDeepPipeline(Uint8List source, ToneAdjustments adj, {int maxDim = 1024}) async {
  if (!adj.hasCustomCurve && !adj.hasHsl) return null;
  try {
    final curve = adj.curve.map((p) => [p.dx, p.dy]).toList();
    return await compute(_deepEntry, <String, dynamic>{
      'bytes': source,
      'curve': curve,
      'hsl': List<double>.from(adj.hsl),
      'maxDim': maxDim,
    });
  } catch (_) {
    return null;
  }
}

/// Complete pixel render used by Zora Studio's CPU fallback preview when the
/// GPU shader is unavailable: the whole `renderToneImage` pipeline (matrix,
/// curve, HSL mixer, colour grading, Texture/Clarity/Dehaze, vignette and
/// grain) is baked into a preview-sized JPEG, so the result must NOT be wrapped
/// in another ColourFilter matrix or grain overlay.
Future<Uint8List?> runFullDeepPipeline(Uint8List source, ToneAdjustments adj, {int maxDim = 1024}) async {
  if (!adj.hasPixelEffects) return null;
  try {
    return await compute(_fullDeepEntry, <String, dynamic>{
      'bytes': source,
      'adj': adj.toJson(),
      'maxDim': maxDim,
    });
  } catch (_) {
    return null;
  }
}

Uint8List? _fullDeepEntry(Map<String, dynamic> args) {
  final bytes = args['bytes'] as Uint8List;
  final maxDim = (args['maxDim'] as int?) ?? 1024;
  img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } catch (_) {
    image = null;
  }
  if (image == null) return null;
  final longSide = math.max(image.width, image.height);
  if (maxDim > 0 && longSide > maxDim) {
    final scale = maxDim / longSide;
    final tw = (image.width * scale).round().clamp(1, 16384);
    final th = (image.height * scale).round().clamp(1, 16384);
    image = img.copyResize(
      image,
      width: tw,
      height: th,
      interpolation: scale <= 0.55 ? img.Interpolation.average : img.Interpolation.linear,
    );
  }
  final adj = ToneAdjustments.fromJson(Map<String, dynamic>.from(args['adj'] as Map));
  final out = renderToneImage(image, adj);
  return img.encodeJpg(out, quality: 90);
}

/// A preview-sized frame rendered by [renderTonePreviewFrame] as RGBA8888
/// pixels. Feeding it straight to `ui.decodeImageFromPixels` avoids the JPEG
/// encode + decode round-trip and the global ImageCache, which keeps repeated
/// slider/mask previews fast and memory-flat.
class TonePreviewFrame {
  final Uint8List rgba;
  final int width;
  final int height;
  const TonePreviewFrame(this.rgba, this.width, this.height);
}

Uint8List? _frameKey;
final Map<int, img.Image> _frameBases = <int, img.Image>{};

/// Decodes [source] once per preview size and caches the RGB uint8 base, so
/// interactive renders never re-decode or re-resize the JPEG. At most two
/// sizes (interactive fast + settled full) are kept in memory.
img.Image? _prepareFrameBase(Uint8List source, int maxDim, {int settleDim = 960}) {
  if (!identical(_frameKey, source)) {
    _frameKey = source;
    _frameBases.clear();
    _geoFrames.clear();
  }
  final hit = _frameBases[maxDim];
  if (hit != null) return hit;
  try {
    // Reuse any cached preview base that is still large enough instead of
    // re-decoding the source photo.
    img.Image? decoded;
    for (final e in _frameBases.entries) {
      if (e.key >= maxDim && (decoded == null || e.value.width > decoded.width)) decoded = e.value;
    }
    if (decoded == null) {
      decoded = img.decodeImage(source);
      if (decoded == null) return null;
      if (decoded.hasPalette || decoded.format != img.Format.uint8 || decoded.numChannels < 3) {
        decoded = decoded.convert(format: img.Format.uint8, numChannels: decoded.hasAlpha ? 4 : 3);
      }
    }
    final longSide = math.max(decoded.width, decoded.height);
    img.Image base = decoded;
    if (maxDim > 0 && longSide > maxDim) {
      final scale = maxDim / longSide;
      final tw = (decoded.width * scale).round().clamp(1, 16384);
      final th = (decoded.height * scale).round().clamp(1, 16384);
      base = img.copyResize(
        decoded,
        width: tw,
        height: th,
        interpolation: scale <= 0.55 ? img.Interpolation.average : img.Interpolation.linear,
      );
    }
    if (base.hasPalette || base.format != img.Format.uint8 || base.numChannels != 3) {
      base = base.convert(format: img.Format.uint8, numChannels: 3);
    }
    // Keep only the two preview sizes so memory stays flat across photos.
    while (_frameBases.length >= 2) {
      _frameBases.remove(_frameBases.keys.first);
    }
    _frameBases[maxDim] = base;
    // If the first request was the fast interactive size, also prepare the
    // settled size right away from the decoded source (one decode total).
    if (maxDim < settleDim && !_frameBases.containsKey(settleDim) && longSide > settleDim) {
      final scale = settleDim / longSide;
      final sw = (decoded.width * scale).round().clamp(1, 16384);
      final sh = (decoded.height * scale).round().clamp(1, 16384);
      var full = img.copyResize(
        decoded,
        width: sw,
        height: sh,
        interpolation: scale <= 0.55 ? img.Interpolation.average : img.Interpolation.linear,
      );
      if (full.hasPalette || full.format != img.Format.uint8 || full.numChannels != 3) {
        full = full.convert(format: img.Format.uint8, numChannels: 3);
      }
      if (_frameBases.length >= 2) _frameBases.remove(_frameBases.keys.first);
      _frameBases[settleDim] = full;
    }
    return base;
  } catch (_) {
    return null;
  }
}

/// Fast, crash-safe preview render for the desktop workspace: uses the cached
/// decoded base for [source] and runs the same [renderToneImage] pipeline as
/// the exporter, returning RGBA8888 pixels (no JPEG encode/decode). With
/// [maxDim] 560 an interactive frame costs a fraction of the full 960 px pass.
TonePreviewFrame? renderTonePreviewFrame(Uint8List source, ToneAdjustments adj, {int maxDim = 960}) {
  final geo = _preparePreviewGeometry(source, maxDim, adj);
  if (geo == null) return null;
  final raw = _renderTonePixels(geo.rgb, geo.width, geo.height, 3, adj);
  return _packRgba(raw, geo.width, geo.height);
}

/// Geometry-only preview frame (crop / quarter turn / straighten applied, no
/// tone passes). The GPU mixer uses it as its texture so tone sliders can keep
/// running on the GPU at full frame rate even while a crop is active.
TonePreviewFrame? renderGeometryPreviewFrame(Uint8List source, ToneAdjustments adj, {int maxDim = 960}) {
  final geo = _preparePreviewGeometry(source, maxDim, adj);
  if (geo == null) return null;
  return _packRgba(geo.rgb, geo.width, geo.height);
}

TonePreviewFrame _packRgba(Uint8List raw, int w, int h) {
  final rgba = Uint8List(w * h * 4);
  for (var i = 0, j = 0, n = w * h * 3; i < n; i += 3, j += 4) {
    rgba[j] = raw[i];
    rgba[j + 1] = raw[i + 1];
    rgba[j + 2] = raw[i + 2];
    rgba[j + 3] = 255;
  }
  return TonePreviewFrame(rgba, w, h);
}

class _GeometryFrame {
  img.Image? base;
  String key = '';
  Uint8List rgb = Uint8List(0);
  int width = 0;
  int height = 0;
}

// Geometry-applied preview pixels per preview size. Crop/rotate/straighten do
// not change while a tone slider is dragged, so the expensive bilinear
// resample runs once and every following frame reuses its packed RGB bytes.
final Map<int, _GeometryFrame> _geoFrames = <int, _GeometryFrame>{};

String _geometryKey(ToneAdjustments a) =>
    '${a.quarterTurns}|${a.straighten.toStringAsFixed(5)}|${a.cropX.toStringAsFixed(5)}|'
    '${a.cropY.toStringAsFixed(5)}|${a.cropW.toStringAsFixed(5)}|${a.cropH.toStringAsFixed(5)}';

_ToneRender? _preparePreviewGeometry(Uint8List source, int maxDim, ToneAdjustments adj) {
  final base = _prepareFrameBase(source, maxDim);
  if (base == null) return null;
  final key = adj.hasGeometry ? _geometryKey(adj) : '';
  final hit = _geoFrames[maxDim];
  if (hit != null && identical(hit.base, base) && hit.key == key) {
    return _ToneRender(hit.rgb, hit.width, hit.height);
  }
  final geo = adj.hasGeometry ? _applyGeometry(base, adj) : base;
  final rgb = geo.toUint8List();
  _geoFrames[maxDim] = _GeometryFrame()
    ..base = base
    ..key = key
    ..rgb = rgb
    ..width = geo.width
    ..height = geo.height;
  return _ToneRender(rgb, geo.width, geo.height);
}

/// Releases the cached preview bases (used by tests and when a workspace
/// closes so a big source photo is not kept alive).
void clearTonePreviewCache() {
  _frameKey = null;
  _frameBases.clear();
  _geoFrames.clear();
}

Uint8List? _deepEntry(Map<String, dynamic> args) {
  final curveRaw = args['curve'] as List;
  final curve = <OffsetDouble>[
    for (final e in curveRaw) OffsetDouble(((e as List)[0] as num).toDouble(), (e[1] as num).toDouble()),
  ];
  final hsl = (args['hsl'] as List).map((e) => (e as num).toDouble()).toList();
  return applyDeepPipelineSync(args['bytes'] as Uint8List, curve, hsl, args['maxDim'] as int);
}

class OffsetDouble {
  final double dx, dy;
  const OffsetDouble(this.dx, this.dy);
}

/// Synchronous core, pure Dart (isolate-safe).
///
/// The decoded + downscaled source is cached for the most recent input bytes
/// (Web/Electron run `compute` inline on the UI isolate, so the cache survives
/// across slider moves) and only the curve LUT / active HSL channels are
/// re-applied per call. The pixel loop avoids per-pixel allocations.
Uint8List? applyDeepPipelineSync(
    Uint8List source, List<OffsetDouble> curvePts, List<double> hsl, int maxDim) {
  final prep = _prepareSource(source, maxDim);
  if (prep == null) return null;
  final image = prep.work;
  final px = image.toUint8List();
  final base = prep.base;
  if (px.length != base.length) return null;
  px.setRange(0, base.length, base);

  final hasCurve = _curveIsCustom(curvePts);
  final hasHsl = hsl.any((v) => v.abs() > 0.01);
  if (!hasCurve && !hasHsl) return img.encodeJpg(image, quality: 92);

  // 256-entry LUT from the tone curve.
  Uint8List? lut;
  if (hasCurve) {
    lut = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      lut[i] = (_evalCurve(curvePts, i / 255.0) * 255.0).clamp(0, 255).round();
    }
  }

  // Only touch channels that actually carry a non-zero amount. Typically the
  // photographer moves one or two channels, which makes the per-pixel loop up
  // to 8x cheaper.
  final actCenter = <double>[];
  final actInvHalf = <double>[];
  final actHue = <double>[];
  final actSat = <double>[];
  final actLum = <double>[];
  if (hasHsl) {
    for (var i = 0; i < 8; i++) {
      final h = hsl[i * 3], s = hsl[i * 3 + 1], l = hsl[i * 3 + 2];
      if (h.abs() <= 0.01 && s.abs() <= 0.01 && l.abs() <= 0.01) continue;
      actCenter.add(_centers[i]);
      actInvHalf.add(1.0 / _halfWidths[i]);
      actHue.add(h * 0.38);
      actSat.add(s * 0.009);
      actLum.add(l * 0.0024);
    }
  }
  final activeCount = actCenter.length;
  final len = px.length;

  if (activeCount == 0) {
    if (hasCurve) {
      for (var o = 0; o < len; o += 3) {
        px[o] = lut![px[o]];
        px[o + 1] = lut[px[o + 1]];
        px[o + 2] = lut[px[o + 2]];
      }
    }
    return img.encodeJpg(image, quality: 90);
  }

  for (var o = 0; o < len; o += 3) {
    var r = px[o], g = px[o + 1], b = px[o + 2];
    if (hasCurve) {
      r = lut![r];
      g = lut[g];
      b = lut[b];
    }
    final rf = r / 255.0, gf = g / 255.0, bf = b / 255.0;
    var maxC = rf > gf ? rf : gf;
    if (bf > maxC) maxC = bf;
    var minC = rf < gf ? rf : gf;
    if (bf < minC) minC = bf;
    var l = (maxC + minC) * 0.5;
    var s = 0.0, h = 0.0;
    final d = maxC - minC;
    if (d > 1e-6) {
      s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC);
      if (maxC == rf) {
        h = (gf - bf) / d + (gf < bf ? 6 : 0);
      } else if (maxC == gf) {
        h = (bf - rf) / d + 2;
      } else {
        h = (rf - gf) / d + 4;
      }
      h *= 60;
    }
    var dh = 0.0, ds = 0.0, dl = 0.0;
    for (var i = 0; i < activeCount; i++) {
      var dist = h - actCenter[i];
      if (dist < 0) dist = -dist;
      if (dist > 180) dist = 360 - dist;
      final wgt = 1 - dist * actInvHalf[i];
      if (wgt > 0) {
        dh += wgt * actHue[i];
        ds += wgt * actSat[i];
        dl += wgt * actLum[i];
      }
    }
    if (dh != 0.0 || ds != 0.0 || dl != 0.0) {
      h = (h + dh) % 360;
      if (h < 0) h += 360;
      s *= 1 + ds;
      if (s < 0) {
        s = 0;
      } else if (s > 1) {
        s = 1;
      }
      l += dl;
      if (l < 0) {
        l = 0;
      } else if (l > 1) {
        l = 1;
      }
      var t2 = 2 * l - 1;
      if (t2 < 0) t2 = -t2;
      final c2 = (1 - t2) * s;
      final hh = h / 60;
      var x = hh % 2 - 1;
      if (x < 0) x = -x;
      final xx = c2 * (1 - x);
      final m = l - c2 / 2;
      double r1, g1, b1;
      if (h < 60) {
        r1 = c2;
        g1 = xx;
        b1 = 0;
      } else if (h < 120) {
        r1 = xx;
        g1 = c2;
        b1 = 0;
      } else if (h < 180) {
        r1 = 0;
        g1 = c2;
        b1 = xx;
      } else if (h < 240) {
        r1 = 0;
        g1 = xx;
        b1 = c2;
      } else if (h < 300) {
        r1 = xx;
        g1 = 0;
        b1 = c2;
      } else {
        r1 = c2;
        g1 = 0;
        b1 = xx;
      }
      var nr = ((r1 + m) * 255.0).round();
      if (nr < 0) {
        nr = 0;
      } else if (nr > 255) {
        nr = 255;
      }
      var ng = ((g1 + m) * 255.0).round();
      if (ng < 0) {
        ng = 0;
      } else if (ng > 255) {
        ng = 255;
      }
      var nb = ((b1 + m) * 255.0).round();
      if (nb < 0) {
        nb = 0;
      } else if (nb > 255) {
        nb = 255;
      }
      r = nr;
      g = ng;
      b = nb;
    }
    px[o] = r;
    px[o + 1] = g;
    px[o + 2] = b;
  }
  return img.encodeJpg(image, quality: 90);
}

class _PreparedSource {
  final img.Image work;
  final Uint8List base;
  const _PreparedSource(this.work, this.base);
}

_PreparedSource? _prepSource;
Uint8List? _prepKey;
int _prepMax = 0;

/// Decodes, downscales and normalises a source photo once per (bytes, maxDim).
/// The returned image is reused as a mutable scratch buffer by the deep
/// pipeline; [base] holds an untouched RGB copy to restore it between runs.
_PreparedSource? _prepareSource(Uint8List source, int maxDim) {
  if (identical(source, _prepKey) && _prepMax == maxDim && _prepSource != null) {
    return _prepSource;
  }
  img.Image? image;
  try {
    image = img.decodeImage(source);
  } catch (_) {
    image = null;
  }
  if (image == null) return null;
  final longSide = image.width > image.height ? image.width : image.height;
  if (maxDim > 0 && longSide > maxDim) {
    final scale = maxDim / longSide;
    final tw = (image.width * scale).round().clamp(1, 16384);
    final th = (image.height * scale).round().clamp(1, 16384);
    image = img.copyResize(
      image,
      width: tw,
      height: th,
      interpolation: scale <= 0.55 ? img.Interpolation.average : img.Interpolation.linear,
    );
  }
  if (image.hasPalette || image.format != img.Format.uint8 || image.numChannels != 3) {
    image = image.convert(format: img.Format.uint8, numChannels: 3);
  }
  final px = image.toUint8List();
  final prep = _PreparedSource(image, Uint8List.fromList(px));
  _prepKey = source;
  _prepMax = maxDim;
  _prepSource = prep;
  return prep;
}

bool _curveIsCustom(List<OffsetDouble> pts) {
  for (final p in pts) {
    if ((p.dx - p.dy).abs() > 0.012) return true;
  }
  return false;
}

double _evalCurve(List<OffsetDouble> pts, double x) {
  if (pts.isEmpty) return x;
  final c = x.clamp(0.0, 1.0);
  if (c <= pts.first.dx) return (pts.first.dy + (c - pts.first.dx)).clamp(0.0, 1.0);
  if (c >= pts.last.dx) return (pts.last.dy + (c - pts.last.dx)).clamp(0.0, 1.0);
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i], b = pts[i + 1];
    if (c >= a.dx && c <= b.dx) {
      final span = b.dx - a.dx;
      if (span <= 1e-6) return b.dy;
      final t = (c - a.dx) / span;
      final s = t * t * (3 - 2 * t);
      return (a.dy + (b.dy - a.dy) * s).clamp(0.0, 1.0);
    }
  }
  return c;
}

const List<double> _centers = [0, 30, 60, 120, 180, 220, 275, 320];
const List<double> _halfWidths = [28, 26, 34, 50, 34, 34, 36, 40];

/// One resolved, effective mask ready for the pixel loop: geometry constants,
/// local-adjustment gains and (for brush masks) a pre-rasterized coverage map.
/// Masks with no local adjustment or no shape are filtered out before this.
class _MaskRuntime {
  final MaskKind kind;
  final bool inverted;
  final double opacity;

  // Linear (pixels): start (ax, ay) and direction (dx, dy).
  final double ax, ay, dx, dy, len2;
  // Radial (pixels): centre (cx, cy), radius and inner edge (0..1 of radius).
  final double cx, cy, radius, innerFrac;
  // Brush: per-pixel coverage 0..255 (raw geometric weight, before invert).
  final Uint8List? coverage;
  final int width;

  // Local adjustments resolved to per-channel gains / slopes / amounts.
  final double rGain, gGain, bGain;
  final double contrastSlope;
  final double hlDelta, shDelta;
  final double clarityK;
  final double dehazeK;
  final double satK, vibK;

  _MaskRuntime._({
    required this.kind,
    required this.inverted,
    required this.opacity,
    required this.ax,
    required this.ay,
    required this.dx,
    required this.dy,
    required this.len2,
    required this.cx,
    required this.cy,
    required this.radius,
    required this.innerFrac,
    required this.coverage,
    required this.width,
    required this.rGain,
    required this.gGain,
    required this.bGain,
    required this.contrastSlope,
    required this.hlDelta,
    required this.shDelta,
    required this.clarityK,
    required this.dehazeK,
    required this.satK,
    required this.vibK,
  });

  factory _MaskRuntime.fromLayer(MaskLayer m, int w, int h) {
    final a = m.adjust;
    final ev = math.pow(2, a.exposure.clamp(-3.0, 3.0)).toDouble();
    final t = a.temp / 100.0;
    final ti = a.tint / 100.0;
    final rGain = ev * (1 + t * 0.24) * (1 - ti * 0.05);
    final gGain = ev * (1 + ti * 0.14);
    final bGain = ev * (1 - t * 0.24) * (1 - ti * 0.05);

    var ax = 0.0, ay = 0.0, dx = 0.0, dy = 0.0, len2 = 0.0;
    if (m.kind == MaskKind.linear && m.points.length >= 2) {
      ax = m.points[0].dx * w;
      ay = m.points[0].dy * h;
      dx = (m.points[1].dx - m.points[0].dx) * w;
      dy = (m.points[1].dy - m.points[0].dy) * h;
      len2 = dx * dx + dy * dy;
    }
    var cx = 0.0, cy = 0.0, radius = 0.0;
    var innerFrac = 1.0;
    if (m.kind == MaskKind.radial && m.points.length >= 2) {
      cx = m.points[0].dx * w;
      cy = m.points[0].dy * h;
      final rx = (m.points[1].dx - m.points[0].dx) * w;
      final ry = (m.points[1].dy - m.points[0].dy) * h;
      radius = math.sqrt(rx * rx + ry * ry);
      innerFrac = (1 - m.feather.clamp(0.0, 100.0) / 100.0).clamp(0.0, 1.0).toDouble();
    }

    // Brush masks are rasterized once into a per-pixel coverage map (taking
    // the max of every soft dab along the stroke), which keeps the per-pixel
    // loop independent of the number of stamps.
    Uint8List? coverage;
    if (m.kind == MaskKind.brush) {
      final cov = Uint8List(w * h);
      final stamps = brushStamps(m, w / h);
      final rPx = m.radius * h;
      if (rPx > 0.25 && stamps.isNotEmpty) {
        final feather = m.feather.clamp(0.0, 100.0) / 100.0;
        final inner = rPx * (1 - feather);
        final span = math.max(1e-4, rPx - inner);
        final r2 = rPx * rPx;
        for (final s in stamps) {
          final sx = s.dx * w, sy = s.dy * h;
          final x0 = math.max(0, (sx - rPx).floor());
          final x1 = math.min(w - 1, (sx + rPx).ceil());
          final y0 = math.max(0, (sy - rPx).floor());
          final y1 = math.min(h - 1, (sy + rPx).ceil());
          for (var y = y0; y <= y1; y++) {
            final ddy = (y + 0.5) - sy;
            final ddy2 = ddy * ddy;
            final row = y * w;
            for (var x = x0; x <= x1; x++) {
              final ddx = (x + 0.5) - sx;
              final d2 = ddx * ddx + ddy2;
              if (d2 >= r2) continue;
              final d = math.sqrt(d2);
              var v = 1.0;
              if (d > inner) {
                final tt = (d - inner) / span;
                v = 1 - tt * tt * (3 - 2 * tt);
              }
              final iv = (v * 255).round();
              if (iv > cov[row + x]) cov[row + x] = iv;
            }
          }
        }
      }
      coverage = cov;
    }

    return _MaskRuntime._(
      kind: m.kind,
      inverted: m.inverted,
      opacity: m.opacity.clamp(0.0, 100.0) / 100.0,
      ax: ax,
      ay: ay,
      dx: dx,
      dy: dy,
      len2: len2,
      cx: cx,
      cy: cy,
      radius: radius,
      innerFrac: innerFrac,
      coverage: coverage,
      width: w,
      rGain: rGain,
      gGain: gGain,
      bGain: bGain,
      contrastSlope: a.contrast >= 0 ? 1 + a.contrast / 100.0 * 0.9 : 1 + a.contrast / 100.0 * 0.7,
      hlDelta: a.highlights / 100.0 * 0.42 * 255.0,
      shDelta: a.shadows / 100.0 * 0.42 * 255.0,
      clarityK: a.clarity / 100.0,
      dehazeK: a.dehaze / 100.0,
      satK: a.saturation / 100.0,
      vibK: a.vibrance / 100.0,
    );
  }

  /// Final 0..1 weight (geometry + invert + opacity) at pixel ([x], [y]) whose
  /// centre is ([px], [py]).
  double weight(int x, int y, double px, double py) {
    double raw;
    switch (kind) {
      case MaskKind.brush:
        final cov = coverage;
        raw = cov == null ? 0 : cov[y * width + x] / 255.0;
        break;
      case MaskKind.linear:
        if (len2 <= 1e-6) return 0;
        final t = ((px - ax) * dx + (py - ay) * dy) / len2;
        if (t <= 0) {
          raw = 0;
        } else if (t >= 1) {
          raw = 1;
        } else {
          raw = t * t * (3 - 2 * t);
        }
        break;
      case MaskKind.radial:
        if (radius <= 1e-3) return 0;
        final ddx = px - cx, ddy = py - cy;
        final d = math.sqrt(ddx * ddx + ddy * ddy) / radius;
        if (d >= 1) {
          raw = 0;
        } else if (d <= innerFrac) {
          raw = 1;
        } else {
          final t = (d - innerFrac) / math.max(1e-4, 1 - innerFrac);
          raw = 1 - t * t * (3 - 2 * t);
        }
        break;
    }
    final v = inverted ? 1 - raw : raw;
    return v * opacity;
  }

  /// Applies the local adjustments to ([r], [g], [b]) (0..255) and writes the
  /// result blended by [weight] back into [out] (3 doubles).
  void apply(double r, double g, double b, double weight, List<double> out) {
    var ar = r * rGain;
    var ag = g * gGain;
    var ab = b * bGain;
    if (contrastSlope != 1.0) {
      ar = (ar - 127.5) * contrastSlope + 127.5;
      ag = (ag - 127.5) * contrastSlope + 127.5;
      ab = (ab - 127.5) * contrastSlope + 127.5;
    }
    if (hlDelta != 0.0 || shDelta != 0.0) {
      final l = ((0.2126 * ar + 0.7152 * ag + 0.0722 * ab) / 255.0).clamp(0.0, 1.0).toDouble();
      if (hlDelta != 0.0 && l > 0.45) {
        final wh = ((l - 0.45) / 0.55).clamp(0.0, 1.0).toDouble();
        final d = hlDelta * wh * wh * (3 - 2 * wh);
        ar += d;
        ag += d;
        ab += d;
      }
      if (shDelta != 0.0 && l < 0.55) {
        final ws = (1 - l / 0.55).clamp(0.0, 1.0).toDouble();
        final d = shDelta * ws * ws * (3 - 2 * ws);
        ar += d;
        ag += d;
        ab += d;
      }
    }
    if (dehazeK != 0.0) {
      final cf = 1 + dehazeK * 0.45;
      ar = (ar - 127.5) * cf + 127.5;
      ag = (ag - 127.5) * cf + 127.5;
      ab = (ab - 127.5) * cf + 127.5;
      final l = 0.2126 * ar + 0.7152 * ag + 0.0722 * ab;
      final sf = 1 + dehazeK * 0.35;
      ar = l + (ar - l) * sf;
      ag = l + (ag - l) * sf;
      ab = l + (ab - l) * sf;
    }
    if (clarityK != 0.0) {
      final l = 0.2126 * ar + 0.7152 * ag + 0.0722 * ab;
      final ln = (l / 255.0).clamp(0.0, 1.0).toDouble();
      final mid = 1 - (2 * ln - 1).abs();
      final f = 1 + clarityK * 0.45 * mid;
      ar = l + (ar - l) * f;
      ag = l + (ag - l) * f;
      ab = l + (ab - l) * f;
    }
    if (satK != 0.0 || vibK != 0.0) {
      final mx = math.max(ar, math.max(ag, ab));
      final mn = math.min(ar, math.min(ag, ab));
      final curSat = ((mx - mn) / 255.0).clamp(0.0, 1.0).toDouble();
      final sf = (1 + satK * 0.85 + vibK * (1 - curSat) * 0.85).clamp(0.0, 2.6).toDouble();
      final l = 0.2126 * ar + 0.7152 * ag + 0.0722 * ab;
      ar = l + (ar - l) * sf;
      ag = l + (ag - l) * sf;
      ab = l + (ab - l) * sf;
    }
    out[0] = r + (ar - r) * weight;
    out[1] = g + (ag - g) * weight;
    out[2] = b + (ab - b) * weight;
  }
}

/// When [out] is provided it is reused for the result (no allocation), which
/// keeps the full-resolution desktop export fast.
List<double> _applyHsl(double r, double g, double b, List<double> hsl, [List<double>? out]) {
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  double l = (maxC + minC) / 2;
  double h = 0, s = 0;
  final d = maxC - minC;
  if (d.abs() > 1e-6) {
    s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC);
    if (maxC == r) {
      h = (g - b) / d + (g < b ? 6 : 0);
    } else if (maxC == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h *= 60;
    if (h < 0) h += 360;
  }
  var dh = 0.0, ds = 0.0, dl = 0.0;
  for (var i = 0; i < 8; i++) {
    var dist = (h - _centers[i]).abs();
    if (dist > 180) dist = 360 - dist;
    final w = 1 - dist / _halfWidths[i];
    if (w <= 0) continue;
    dh += w * hsl[i * 3];
    ds += w * hsl[i * 3 + 1];
    dl += w * hsl[i * 3 + 2];
  }
  if (dh.abs() < 0.01 && ds.abs() < 0.01 && dl.abs() < 0.01) {
    if (out != null) {
      out[0] = r;
      out[1] = g;
      out[2] = b;
      return out;
    }
    return <double>[r, g, b];
  }
  h = (h + dh / 100.0 * 38.0) % 360;
  if (h < 0) h += 360;
  s = (s * (1 + ds / 100.0 * 0.9)).clamp(0.0, 1.0);
  l = (l + dl / 100.0 * 0.24).clamp(0.0, 1.0);
  final c = (1 - (2 * l - 1).abs()) * s;
  final x = c * (1 - ((h / 60) % 2 - 1).abs());
  final m = l - c / 2;
  double r1 = 0, g1 = 0, b1 = 0;
  if (h < 60) {
    r1 = c;
    g1 = x;
  } else if (h < 120) {
    r1 = x;
    g1 = c;
  } else if (h < 180) {
    g1 = c;
    b1 = x;
  } else if (h < 240) {
    g1 = x;
    b1 = c;
  } else if (h < 300) {
    r1 = x;
    b1 = c;
  } else {
    r1 = c;
    b1 = x;
  }
  if (out != null) {
    out[0] = r1 + m;
    out[1] = g1 + m;
    out[2] = b1 + m;
    return out;
  }
  return <double>[r1 + m, g1 + m, b1 + m];
}

/// Rotates a decoded source by its 90° steps, then applies straighten + crop
/// with bilinear sampling so preview and export share the exact same geometry.
img.Image _applyGeometry(img.Image src, ToneAdjustments adj) {
  final sw = src.width, sh = src.height, sch = src.numChannels;
  final sp = src.toUint8List();
  final turns = ((adj.quarterTurns % 4) + 4) % 4;
  final W = turns.isOdd ? sh : sw;
  final H = turns.isOdd ? sw : sh;

  Uint8List orientedBytes = sp;
  img.Image? orientedImage;
  if (turns != 0) {
    final dst = Uint8List(W * H * 3);
    for (var sy = 0; sy < sh; sy++) {
      for (var sx = 0; sx < sw; sx++) {
        int dx, dy;
        switch (turns) {
          case 1:
            dx = sh - 1 - sy;
            dy = sx;
          case 2:
            dx = sw - 1 - sx;
            dy = sh - 1 - sy;
          default: // 3 == 270° clockwise
            dx = sy;
            dy = sw - 1 - sx;
        }
        final si = (sy * sw + sx) * sch;
        final di = (dy * W + dx) * 3;
        dst[di] = sp[si];
        dst[di + 1] = sp[si + 1];
        dst[di + 2] = sp[si + 2];
      }
    }
    orientedBytes = dst;
    orientedImage = img.Image.fromBytes(
      width: W,
      height: H,
      bytes: dst.buffer,
      numChannels: 3,
      order: img.ChannelOrder.rgb,
      exif: src.exif,
      iccp: src.iccProfile,
    );
  }

  final cx = adj.cropX.clamp(0.0, 1.0).toDouble();
  final cy = adj.cropY.clamp(0.0, 1.0).toDouble();
  final cw = adj.cropW.clamp(0.04, 1.0).toDouble();
  final ch = adj.cropH.clamp(0.04, 1.0).toDouble();
  final outW = math.max(1, (W * cw).round());
  final outH = math.max(1, (H * ch).round());
  final straight = adj.straighten.abs() >= 0.0001;
  final fullFrame = !straight &&
      cx <= 0.000001 &&
      cy <= 0.000001 &&
      (cw - 1).abs() <= 0.000001 &&
      (ch - 1).abs() <= 0.000001 &&
      outW == W &&
      outH == H;
  if (fullFrame) {
    return turns == 0 ? src : orientedImage!;
  }

  final och = turns == 0 ? sch : 3;
  final out = Uint8List(outW * outH * 3);
  final theta = straight ? adj.straighten * math.pi / 180.0 : 0.0;
  final cosT = math.cos(theta), sinT = math.sin(theta);
  final absC = cosT.abs(), absS = sinT.abs();
  // Cover scale: the rotated image always fills the whole output rectangle,
  // so straightening never leaves black triangular corners.
  final scale = straight
      ? math.max((W * absC + H * absS) / W, (W * absS + H * absC) / H)
      : 1.0;
  final invScale = 1.0 / scale;
  final xStart = cx * W, yStart = cy * H;
  final spanX = cw * W, spanY = ch * H;
  final halfW = W * 0.5, halfH = H * 0.5;

  for (var oy = 0; oy < outH; oy++) {
    final fy = yStart + (oy + 0.5) / outH * spanY;
    final dyp = fy - halfH;
    for (var ox = 0; ox < outW; ox++) {
      final fx = xStart + (ox + 0.5) / outW * spanX;
      double sx, sy;
      if (straight) {
        final dxp = fx - halfW;
        sx = (dxp * cosT + dyp * sinT) * invScale + halfW;
        sy = (-dxp * sinT + dyp * cosT) * invScale + halfH;
      } else {
        sx = fx;
        sy = fy;
      }
      // Bilinear sample from pixel-centre coordinates.
      final ux = sx - 0.5, uy = sy - 0.5;
      final xf = ux.floor(), yf = uy.floor();
      final tx = ux - xf, ty = uy - yf;
      var x0 = xf, x1 = xf + 1, y0 = yf, y1 = yf + 1;
      if (x0 < 0) x0 = 0;
      if (x0 >= W) x0 = W - 1;
      if (x1 < 0) x1 = 0;
      if (x1 >= W) x1 = W - 1;
      if (y0 < 0) y0 = 0;
      if (y0 >= H) y0 = H - 1;
      if (y1 < 0) y1 = 0;
      if (y1 >= H) y1 = H - 1;
      final i00 = (y0 * W + x0) * och;
      final i10 = (y0 * W + x1) * och;
      final i01 = (y1 * W + x0) * och;
      final i11 = (y1 * W + x1) * och;
      final w00 = (1 - tx) * (1 - ty), w10 = tx * (1 - ty);
      final w01 = (1 - tx) * ty, w11 = tx * ty;
      final di = (oy * outW + ox) * 3;
      for (var c = 0; c < 3; c++) {
        final v = orientedBytes[i00 + c] * w00 +
            orientedBytes[i10 + c] * w10 +
            orientedBytes[i01 + c] * w01 +
            orientedBytes[i11 + c] * w11;
        out[di + c] = v.round().clamp(0, 255);
      }
    }
  }
  return img.Image.fromBytes(
    width: outW,
    height: outH,
    bytes: out.buffer,
    numChannels: 3,
    order: img.ChannelOrder.rgb,
    exif: src.exif,
    iccp: src.iccProfile,
  );
}

/// Edge-preserving luminance noise reduction + chroma noise smoothing, done
/// before the tone pipeline so the adjustments work on cleaner pixels.
Uint8List _denoisePixels(
    Uint8List src, int w, int h, int ch, double luminance, double color) {
  final strength = (luminance / 100.0).clamp(0.0, 1.0).toDouble();
  final chroma = (color / 100.0).clamp(0.0, 1.0).toDouble();
  if ((strength <= 0.001 && chroma <= 0.001) || w < 3 || h < 3) {
    return Uint8List.fromList(src);
  }
  final out = Uint8List.fromList(src);
  final sigma = 0.025 + strength * 0.17;
  final edgeFactor = 1.0 / (sigma * sigma);
  final lumaMix = strength * 0.92;
  final chromaMix = chroma * 0.9;
  for (var y = 0; y < h; y++) {
    final y0 = y > 0 ? y - 1 : 0;
    final y1 = y < h - 1 ? y + 1 : h - 1;
    for (var x = 0; x < w; x++) {
      final x0 = x > 0 ? x - 1 : 0;
      final x1 = x < w - 1 ? x + 1 : w - 1;
      final oi = (y * w + x) * ch;
      final oR = src[oi].toDouble(), oG = src[oi + 1].toDouble(), oB = src[oi + 2].toDouble();
      final oL = (0.2126 * oR + 0.7152 * oG + 0.0722 * oB) / 255.0;
      var wsum = 0.0;
      var wsR = 0.0, wsG = 0.0, wsB = 0.0;
      var uR = 0.0, uG = 0.0, uB = 0.0;
      var count = 0;
      for (var yy = y0; yy <= y1; yy++) {
        for (var xx = x0; xx <= x1; xx++) {
          final ni = (yy * w + xx) * ch;
          final nR = src[ni].toDouble(), nG = src[ni + 1].toDouble(), nB = src[ni + 2].toDouble();
          uR += nR;
          uG += nG;
          uB += nB;
          count++;
          final nL = (0.2126 * nR + 0.7152 * nG + 0.0722 * nB) / 255.0;
          final dl = nL - oL;
          final wt = 1.0 / (1.0 + dl * dl * edgeFactor);
          wsum += wt;
          wsR += nR * wt;
          wsG += nG * wt;
          wsB += nB * wt;
        }
      }
      var r = oR, g = oG, b = oB;
      if (lumaMix > 0.001 && wsum > 0) {
        r = oR + (wsR / wsum - oR) * lumaMix;
        g = oG + (wsG / wsum - oG) * lumaMix;
        b = oB + (wsB / wsum - oB) * lumaMix;
      }
      if (chromaMix > 0.001 && count > 0) {
        uR /= count;
        uG /= count;
        uB /= count;
        final baseL = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final avgL = 0.2126 * uR + 0.7152 * uG + 0.0722 * uB;
        // Keep the current luminance, pull only chroma differences toward
        // the local neighbourhood average.
        r += ((uR - avgL) - (r - baseL)) * chromaMix;
        g += ((uG - avgL) - (g - baseL)) * chromaMix;
        b += ((uB - avgL) - (b - baseL)) * chromaMix;
      }
      out[oi] = r.round().clamp(0, 255);
      out[oi + 1] = g.round().clamp(0, 255);
      out[oi + 2] = b.round().clamp(0, 255);
    }
  }
  return out;
}

/// Spot heal: each dab blends a feathered ellipse toward the average colour of
/// the untouched ring around it, so blemishes, dust spots and sensor specks
/// disappear without flattening their surroundings.
void _applyHealSpots(Uint8List px, int w, int h, List<HealSpot> spots) {
  if (w < 2 || h < 2) return;
  final minSide = math.min(w, h).toDouble();
  for (final spot in spots) {
    final strength = (spot.strength / 100.0).clamp(0.0, 1.0).toDouble();
    if (strength <= 0.001) continue;
    final cx = spot.x * w, cy = spot.y * h;
    final radius = math.max(1.5, spot.radius * minSide);
    final ringR = radius * 1.28;
    var sr = 0.0, sg = 0.0, sb = 0.0;
    var n = 0;
    const samples = 48;
    for (var i = 0; i < samples; i++) {
      final a = i / samples * math.pi * 2.0;
      final ca = math.cos(a), sa = math.sin(a);
      for (final mul in const [1.0, 1.22]) {
        final sx = (cx + ca * ringR * mul).round().clamp(0, w - 1);
        final sy = (cy + sa * ringR * mul).round().clamp(0, h - 1);
        final idx = (sy * w + sx) * 3;
        sr += px[idx];
        sg += px[idx + 1];
        sb += px[idx + 2];
        n++;
      }
    }
    if (n == 0) continue;
    final ar = sr / n, ag = sg / n, ab = sb / n;
    final x0 = math.max(0, (cx - radius).floor());
    final x1 = math.min(w - 1, (cx + radius).ceil());
    final y0 = math.max(0, (cy - radius).floor());
    final y1 = math.min(h - 1, (cy + radius).ceil());
    for (var y = y0; y <= y1; y++) {
      final dy = y + 0.5 - cy;
      for (var x = x0; x <= x1; x++) {
        final dx = x + 0.5 - cx;
        final d = math.sqrt(dx * dx + dy * dy) / radius;
        if (d >= 1.0) continue;
        final t = ((d - 0.5) / 0.5).clamp(0.0, 1.0);
        final feather = 1.0 - t * t * (3.0 - 2.0 * t);
        final a = feather * strength;
        final idx = (y * w + x) * 3;
        final r = (px[idx] + (ar - px[idx]) * a).round();
        final g = (px[idx + 1] + (ag - px[idx + 1]) * a).round();
        final b = (px[idx + 2] + (ab - px[idx + 2]) * a).round();
        px[idx] = r.clamp(0, 255);
        px[idx + 1] = g.clamp(0, 255);
        px[idx + 2] = b.clamp(0, 255);
      }
    }
  }
}

/// Full-resolution CPU render of the complete non-destructive look, used by
/// the Zora Studio exporter (pure Dart, no dart:ui dependency, so it
/// also runs on Web / Electron):
/// 0. quarter turn + straighten + crop, luminance/chroma noise reduction
/// 1. 4x5 colour matrix (exposure, contrast, WB, tone offsets, vibrance,
///    saturation, clarity)
/// 2. tone curve LUT
/// 3. 8-channel HSL mixer
/// 4. vignette
/// 5. film grain
/// EXIF metadata of [src] is carried over to the result.
img.Image renderToneImage(img.Image src, ToneAdjustments adj) {
  final srcExif = src.exif;
  final srcIcc = src.iccProfile;
  final rendered = _renderToneCore(src, adj);
  return img.Image.fromBytes(
    width: rendered.width,
    height: rendered.height,
    bytes: rendered.rgb.buffer,
    numChannels: 3,
    order: img.ChannelOrder.rgb,
    exif: srcExif,
    iccp: srcIcc,
  );
}

class _ToneRender {
  final Uint8List rgb;
  final int width;
  final int height;
  const _ToneRender(this.rgb, this.width, this.height);
}

/// Normalises the source, applies crop / rotation / straighten and runs the
/// tone pipeline, returning tightly packed RGB pixels plus output dimensions.
/// Preview frames use this directly so no intermediate [img.Image] wrapper or
/// extra full-frame copy is needed.
_ToneRender _renderToneCore(img.Image src, ToneAdjustments adj) {
  var im = src;
  if (im.hasPalette || im.format != img.Format.uint8 || im.numChannels < 3) {
    im = im.convert(format: img.Format.uint8, numChannels: im.hasAlpha ? 4 : 3);
  }
  if (adj.hasGeometry) im = _applyGeometry(im, adj);
  final w = im.width, h = im.height, ch = im.numChannels;
  return _ToneRender(_renderTonePixels(im.toUint8List(), w, h, ch, adj), w, h);
}

/// Pixel passes on prepared (geometry-applied) pixel bytes: [rawPx] holds
/// [ch] interleaved bytes per pixel (3 = RGB, 4 = RGBA) in row-major order.
Uint8List _renderTonePixels(Uint8List rawPx, int w, int h, int ch, ToneAdjustments adj) {
  final out = Uint8List(w * h * 3);

  final hasCurve = adj.hasCustomCurve;
  final hasHsl = adj.hasHsl;
  final hasGrading = adj.hasGrading;
  final gradingBw = adj.gradingBw;
  final hasDehaze = adj.dehaze.abs() > 0.001;
  final dehazeD = adj.dehaze / 100.0;
  final vigAmt = adj.vignette / 100.0;
  final hasVig = vigAmt.abs() > 0.0001;
  final grainI = adj.grain > 0 ? adj.grain / 100.0 : 0.0;
  final hasSpots = adj.spots.isNotEmpty;
  final nrActive =
      adj.hasDetailEffects && (adj.noiseReduction > 0.001 || adj.colorNoiseReduction > 0.001);
  final texAmt = adj.texture / 100.0;
  final claAmt = adj.clarity / 100.0;
  final sharpAmt = adj.sharpness / 100.0;
  final needsDetail = texAmt.abs() > 0.001 || claAmt.abs() > 0.001 || sharpAmt.abs() > 0.001;

  // Local masks (Lightroom-style linear / radial / brush gradients) are
  // resolved once here and applied after the global look, before vignette and
  // grain, so global vs. local edits stack the way photographers expect.
  final maskRuntimes = <_MaskRuntime>[
    for (final mk in adj.masks)
      if (mk.isEffective) _MaskRuntime.fromLayer(mk, w, h),
  ];
  final maskCount = maskRuntimes.length;

  final m = adj.toMatrix();
  final mr0 = m[0], mr1 = m[1], mr2 = m[2], mrc = m[4];
  final mg0 = m[5], mg1 = m[6], mg2 = m[7], mgc = m[9];
  final mb0 = m[10], mb1 = m[11], mb2 = m[12], mbc = m[14];
  final matrixIdentity = mr0 == 1.0 &&
      mr1 == 0.0 &&
      mr2 == 0.0 &&
      mrc == 0.0 &&
      mg0 == 0.0 &&
      mg1 == 1.0 &&
      mg2 == 0.0 &&
      mgc == 0.0 &&
      mb0 == 0.0 &&
      mb1 == 0.0 &&
      mb2 == 1.0 &&
      mbc == 0.0;

  // Nothing to grade (plain export, untouched preview or geometry-only crop /
  // compare frames): skip the per-pixel pass and just repack RGB.
  if (matrixIdentity &&
      !hasCurve &&
      !hasHsl &&
      !hasGrading &&
      !needsDetail &&
      !nrActive &&
      !hasDehaze &&
      !hasVig &&
      grainI <= 0 &&
      maskCount == 0 &&
      !hasSpots) {
    if (ch == 3) {
      final n = w * h * 3;
      if (rawPx.length == n) {
        out.setRange(0, n, rawPx);
      } else {
        for (var i = 0; i < n; i++) {
          out[i] = rawPx[i];
        }
      }
    } else {
      for (var i = 0, j = 0, n = w * h; i < n; i++, j += ch) {
        final o = i * 3;
        out[o] = rawPx[j];
        out[o + 1] = rawPx[j + 1];
        out[o + 2] = rawPx[j + 2];
      }
    }
    return out;
  }

  final sp = nrActive
      ? _denoisePixels(rawPx, w, h, ch, adj.noiseReduction, adj.colorNoiseReduction)
      : rawPx;

  Uint8List? lut;
  if (hasCurve) {
    lut = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      lut[i] = (evaluateCurve(adj.curve, i / 255.0) * 255.0).round().clamp(0, 255);
    }
  }
  final hsl = adj.hsl;
  final tmp = List<double>.filled(3, 0.0);

  // Colour grading: pre-compute the tint and luminance offsets for the four
  // tonal zones. Hue/saturation pick a wheel colour; luminance shifts the zone.
  final gTint = List<double>.filled(12, 0);
  final gLum = List<double>.filled(4, 0);
  if (hasGrading) {
    for (var z = 0; z < 4; z++) {
      final hue = adj.grading[z * 3];
      final sat = adj.grading[z * 3 + 1];
      final lum = adj.grading[z * 3 + 2];
      gLum[z] = lum / 100.0;
      if (sat.abs() > 0.001) {
        final rgb = _hsvToRgb(hue / 360.0, 1.0, 1.0);
        final s = sat / 100.0;
        gTint[z * 3] = (rgb[0] - 0.5) * s;
        gTint[z * 3 + 1] = (rgb[1] - 0.5) * s;
        gTint[z * 3 + 2] = (rgb[2] - 0.5) * s;
      }
    }
  }

  // Local-contrast detail (Texture + Clarity) needs a blurred luminance
  // reference. A summed-area table keeps the extra cost per pixel constant.
  Float32List? lum;
  Float64List? integral;
  var texRadius = 2;
  var claRadius = 8;
  var sharpRadius = 1;
  if (needsDetail) {
    sharpRadius = math.max(1, (math.min(w, h) / 900).round());
    lum = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      final rowBase = y * w;
      for (var x = 0; x < w; x++) {
        final o = (rowBase + x) * ch;
        lum[rowBase + x] = (0.2126 * sp[o] + 0.7152 * sp[o + 1] + 0.0722 * sp[o + 2]) / 255.0;
      }
    }
    final iw = w + 1;
    integral = Float64List(iw * (h + 1));
    for (var y = 0; y < h; y++) {
      var rowSum = 0.0;
      final rowBase = y * w;
      for (var x = 0; x < w; x++) {
        rowSum += lum[rowBase + x];
        integral[(y + 1) * iw + x + 1] = integral[y * iw + x + 1] + rowSum;
      }
    }
    claRadius = math.max(3, (math.min(w, h) / 110).round());
  }
  final iw = w + 1;

  final vigInner = (0.12 + (adj.vignetteMidpoint / 100.0).clamp(0.0, 1.0) * 0.62).toDouble();
  final vigFeather = (0.05 + (adj.vignetteFeather / 100.0).clamp(0.0, 1.0) * 0.75).toDouble();
  final vigRound = (adj.vignetteRoundness / 100.0).clamp(0.0, 1.0).toDouble();
  final vigHigh = (adj.vignetteHighlights / 100.0).clamp(0.0, 1.0).toDouble();

  final rnd = grainI > 0 ? math.Random(7) : null;
  // Matches the preview's seeded speckle overlay (30% of preview density so
  // the grain reads as fine film texture at print resolution).
  final grainChance = 0.03 * (0.35 + grainI);
  final lightA = 0.04 + grainI * 0.16;
  final darkA = 0.05 + grainI * 0.20;

  for (var y = 0; y < h; y++) {
    final dy = (y + 0.5) / h * 2 - 1;
    final dy2 = dy * dy;
    final rowBase = y * w;
    for (var x = 0; x < w; x++) {
      final o = (rowBase + x) * ch;
      final pr = sp[o].toDouble(), pg = sp[o + 1].toDouble(), pb = sp[o + 2].toDouble();
      var rr = mr0 * pr + mr1 * pg + mr2 * pb + mrc;
      var gg = mg0 * pr + mg1 * pg + mg2 * pb + mgc;
      var bb = mb0 * pr + mb1 * pg + mb2 * pb + mbc;
      var ir = rr.round();
      if (ir < 0) {
        ir = 0;
      } else if (ir > 255) {
        ir = 255;
      }
      var ig = gg.round();
      if (ig < 0) {
        ig = 0;
      } else if (ig > 255) {
        ig = 255;
      }
      var ib = bb.round();
      if (ib < 0) {
        ib = 0;
      } else if (ib > 255) {
        ib = 255;
      }
      if (lut != null) {
        ir = lut[ir];
        ig = lut[ig];
        ib = lut[ib];
      }
      var r = ir.toDouble(), g = ig.toDouble(), b = ib.toDouble();
      if (hasHsl) {
        _applyHsl(r / 255.0, g / 255.0, b / 255.0, hsl, tmp);
        r = tmp[0] * 255.0;
        g = tmp[1] * 255.0;
        b = tmp[2] * 255.0;
      }
      var luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      if (gradingBw) {
        final grey = luma * 255.0;
        r = grey;
        g = grey;
        b = grey;
      }
      if (hasGrading) {
        final ws = 1 - _smoothstep(0.0, 0.55, luma);
        final wm = 1 - _smoothstep(0.0, 0.45, (luma - 0.5).abs());
        final wh = _smoothstep(0.45, 1.0, luma);
        final tintR = ws * gTint[0] + wm * gTint[3] + wh * gTint[6] + gTint[9];
        final tintG = ws * gTint[1] + wm * gTint[4] + wh * gTint[7] + gTint[10];
        final tintB = ws * gTint[2] + wm * gTint[5] + wh * gTint[8] + gTint[11];
        final lumAdd = (ws * gLum[0] + wm * gLum[1] + wh * gLum[2] + gLum[3]) * 0.18;
        r += tintR * 0.35 * 255.0 + lumAdd * 255.0;
        g += tintG * 0.35 * 255.0 + lumAdd * 255.0;
        b += tintB * 0.35 * 255.0 + lumAdd * 255.0;
      }
      if (needsDetail) {
        final idx = rowBase + x;
        final x0t = math.max(0, x - texRadius), x1t = math.min(w - 1, x + texRadius);
        final y0t = math.max(0, y - texRadius), y1t = math.min(h - 1, y + texRadius);
        final areaT = (x1t - x0t + 1) * (y1t - y0t + 1);
        final sumT = integral![(y1t + 1) * iw + x1t + 1] -
            integral[y0t * iw + x1t + 1] -
            integral[(y1t + 1) * iw + x0t] +
            integral[y0t * iw + x0t];
        final x0c = math.max(0, x - claRadius), x1c = math.min(w - 1, x + claRadius);
        final y0c = math.max(0, y - claRadius), y1c = math.min(h - 1, y + claRadius);
        final areaC = (x1c - x0c + 1) * (y1c - y0c + 1);
        final sumC = integral[(y1c + 1) * iw + x1c + 1] -
            integral[y0c * iw + x1c + 1] -
            integral[(y1c + 1) * iw + x0c] +
            integral[y0c * iw + x0c];
        final detailT = (lum![idx] - sumT / areaT) * 255.0 * texAmt * 0.9;
        final midMask = 1 - (2 * luma - 1).abs();
        final detailC = (lum[idx] - sumC / areaC) * 255.0 * claAmt * 0.8 * midMask;
        var add = detailT + detailC;
        if (sharpAmt.abs() > 0.001) {
          final x0s = math.max(0, x - sharpRadius), x1s = math.min(w - 1, x + sharpRadius);
          final y0s = math.max(0, y - sharpRadius), y1s = math.min(h - 1, y + sharpRadius);
          final areaS = (x1s - x0s + 1) * (y1s - y0s + 1);
          final sumS = integral[(y1s + 1) * iw + x1s + 1] -
              integral[y0s * iw + x1s + 1] -
              integral[(y1s + 1) * iw + x0s] +
              integral[y0s * iw + x0s];
          // Unsharp mask: add back the high-frequency luminance difference
          // measured against a small neighbourhood.
          add += (lum[idx] - sumS / areaS) * 255.0 * sharpAmt * 1.45;
        }
        r += add;
        g += add;
        b += add;
        luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      }
      if (hasDehaze) {
        final d = dehazeD;
        final contrastF = 1 + d * 0.45;
        r = (r - 127.5) * contrastF + 127.5;
        g = (g - 127.5) * contrastF + 127.5;
        b = (b - 127.5) * contrastF + 127.5;
        final satF = 1 + d * 0.35;
        r = luma * 255.0 + (r - luma * 255.0) * satF;
        g = luma * 255.0 + (g - luma * 255.0) * satF;
        b = luma * 255.0 + (b - luma * 255.0) * satF;
        luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      }
      if (maskCount > 0) {
        final pxc = x + 0.5, pyc = y + 0.5;
        for (var mi = 0; mi < maskCount; mi++) {
          final mk = maskRuntimes[mi];
          final weight = mk.weight(x, y, pxc, pyc);
          if (weight <= 0.0005) continue;
          mk.apply(r, g, b, weight, tmp);
          r = tmp[0];
          g = tmp[1];
          b = tmp[2];
        }
        luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      }
      if (hasVig) {
        final dx = (x + 0.5) / w * 2 - 1;
        final radial = math.sqrt(dx * dx + dy2);
        final square = math.max(dx.abs(), dy.abs());
        final shape = radial + (square - radial) * vigRound;
        var t = (shape - vigInner) / vigFeather;
        if (t > 1.0) t = 1.0;
        if (t > 0.0) {
          t = t * t * (3 - 2 * t);
          var strength = t * vigAmt * 0.9;
          final style = adj.vignetteStyle;
          if (style == 2) {
            // Paint Overlay: blend toward black (darken) or white (brighten).
            if (strength > 0) {
              final k = 1 - strength;
              r *= k;
              g *= k;
              b *= k;
            } else {
              final add = -strength;
              r += (255.0 - r) * add;
              g += (255.0 - g) * add;
              b += (255.0 - b) * add;
            }
          } else {
            // Highlight Priority (0) and Color Priority (1): highlights
            // protection scales the effect down in the brightest corners.
            if (vigHigh > 0) {
              strength *= (1 - luma.clamp(0.0, 1.0) * vigHigh * 0.85);
            }
            if (style == 1) {
              // Color Priority: scale luminance but keep more chroma.
              final k = 1 - strength;
              final newLuma = luma * k;
              final chroma = 0.55 + 0.45 * k;
              r = (newLuma + (r / 255.0 - luma) * chroma) * 255.0;
              g = (newLuma + (g / 255.0 - luma) * chroma) * 255.0;
              b = (newLuma + (b / 255.0 - luma) * chroma) * 255.0;
            } else {
              final k = 1 - strength;
              r *= k;
              g *= k;
              b *= k;
            }
          }
        }
      }
      if (rnd != null) {
        if (rnd.nextDouble() < grainChance) {
          final k = rnd.nextBool() ? 1 - lightA : 1 - darkA;
          r *= k;
          g *= k;
          b *= k;
        }
      }
      final po = (rowBase + x) * 3;
      var vr = r.round();
      out[po] = vr < 0 ? 0 : (vr > 255 ? 255 : vr);
      var vg = g.round();
      out[po + 1] = vg < 0 ? 0 : (vg > 255 ? 255 : vg);
      var vb = b.round();
      out[po + 2] = vb < 0 ? 0 : (vb > 255 ? 255 : vb);
    }
  }

  // Spot heal runs last so the dab matches the final tone of its surroundings.
  if (hasSpots) _applyHealSpots(out, w, h, adj.spots);
  return out;
}

double _smoothstep(double edge0, double edge1, double x) {
  if (edge0 == edge1) return x < edge0 ? 0 : 1;
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

List<double> _hsvToRgb(double h, double s, double v) {
  final hh = (h % 1.0) * 6.0;
  final i = hh.floor();
  final f = hh - i;
  final p = v * (1 - s);
  final q = v * (1 - s * f);
  final t = v * (1 - s * (1 - f));
  switch (i % 6) {
    case 0:
      return [v, t, p];
    case 1:
      return [q, v, p];
    case 2:
      return [p, v, t];
    case 3:
      return [p, q, v];
    case 4:
      return [t, p, v];
    default:
      return [v, p, q];
  }
}
