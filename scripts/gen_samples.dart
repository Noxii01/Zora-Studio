// Generates the built-in high-resolution sample photographs used by every
// tool so the whole app is testable offline without importing anything.
// Run: dart run scripts/gen_samples.dart
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
double _lerp(double a, double b, double t) => a + (b - a) * t;
double _smooth(double t) => t * t * (3 - 2 * t);

double _hash(int x, int y, int seed) {
  var h = (x * 374761393 + y * 668265263 + seed * 982451653) & 0x7fffffff;
  h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
  return ((h ^ (h >> 16)) & 0xffff) / 65535.0;
}

double _noise(double x, double y, int seed) {
  final xi = x.floor(), yi = y.floor();
  final xf = x - xi, yf = y - yi;
  final u = _smooth(xf), v = _smooth(yf);
  final a = _hash(xi, yi, seed), b = _hash(xi + 1, yi, seed);
  final c = _hash(xi, yi + 1, seed), d = _hash(xi + 1, yi + 1, seed);
  return _lerp(_lerp(a, b, u), _lerp(c, d, u), v);
}

double _fbm(double x, double y, int seed, {int oct = 4}) {
  double s = 0, amp = 0.5, f = 1, tot = 0;
  for (var i = 0; i < oct; i++) {
    s += _noise(x * f, y * f, seed + i * 17) * amp;
    tot += amp;
    amp *= 0.5;
    f *= 2;
  }
  return s / tot;
}

void _put(img.Image im, int x, int y, double r, double g, double b) {
  im.setPixelRgb(x, y, (_clamp01(r) * 255).round(), (_clamp01(g) * 255).round(), (_clamp01(b) * 255).round());
}

void _blend(img.Image im, int x, int y, double r, double g, double b, double a) {
  if (x < 0 || y < 0 || x >= im.width || y >= im.height) return;
  final p = im.getPixel(x, y);
  _put(im, x, y, _lerp(p.r / 255, r, a), _lerp(p.g / 255, g, a), _lerp(p.b / 255, b, a));
}

double _ridge(double x, int seed, double base, double rough) {
  // 1D fractal ridge line, returns height fraction (0 = top, 1 = bottom)
  double s = 0, amp = 0.5, f = 1, tot = 0;
  for (var i = 0; i < 5; i++) {
    s += (1 - (_noise(x * f * 3.1 + i * 10, seed * 0.37 + i, seed + i) * 2 - 1).abs()) * amp;
    tot += amp;
    amp *= 0.5;
    f *= 2.1;
  }
  return base - (s / tot) * rough;
}

void _addStars(img.Image im, math.Random rnd, int count, double maxY, {int seed = 3}) {
  for (var i = 0; i < count; i++) {
    final x = rnd.nextInt(im.width);
    final y = (rnd.nextDouble() * im.height * maxY).round();
    final mag = math.pow(rnd.nextDouble(), 3.2).toDouble();
    final rad = 0.4 + mag * 1.9;
    final warm = rnd.nextDouble() * 0.35;
    for (var dx = -3; dx <= 3; dx++) {
      for (var dy = -3; dy <= 3; dy++) {
        final d = math.sqrt(dx * dx + dy * dy);
        final a = _clamp01(1 - d / (rad + 0.8)) * (0.35 + 0.65 * mag);
        if (a <= 0) continue;
        final px = x + dx, py = y + dy;
        if (px < 0 || py < 0 || px >= im.width || py >= im.height) continue;
        _blend(im, px, py, 0.85 + warm * 0.3, 0.9, 1.0 - warm * 0.4, a);
      }
    }
  }
}

void sunset() {
  const w = 1920, h = 1280;
  final im = img.Image(width: w, height: h);
  final rnd = math.Random(7);
  for (var y = 0; y < h; y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      double r, g, b;
      if (v < 0.62) {
        final t = v / 0.62;
        // deep blue -> violet -> orange -> gold near horizon
        r = _lerp(0.05, 0.99, math.pow(t, 2.1).toDouble());
        g = _lerp(0.11, 0.52, math.pow(t, 2.4).toDouble());
        b = _lerp(0.28, 0.24, math.pow(t, 1.6).toDouble());
        // sun glow
        final sx = 0.62, sy = 0.585;
        final d = math.sqrt(math.pow((u - sx) * 1.77, 2) + math.pow(v - sy, 2));
        final glow = math.exp(-d * 13) * 0.9 + math.exp(-d * 3.2) * 0.35;
        r = _clamp01(r + glow * 1.0);
        g = _clamp01(g + glow * 0.72);
        b = _clamp01(b + glow * 0.28);
        final disc = d < 0.036 ? 1.0 : 0.0;
        r = _lerp(r, 1.0, disc);
        g = _lerp(g, 0.93, disc);
        b = _lerp(b, 0.72, disc);
        // wispy clouds
        final cloud = _fbm(u * 4.2 + 1.3, v * 13 - 1.0, 11, oct: 5);
        final cmask = _smooth(_clamp01((cloud - 0.52) * 5)) * (1 - t * 0.55) * 0.85;
        final lit = _clamp01(1 - ((u - 0.62).abs() * 1.25));
        r = _lerp(r, _lerp(0.55, 1.0, lit), cmask * 0.65);
        g = _lerp(g, _lerp(0.38, 0.66, lit), cmask * 0.65);
        b = _lerp(b, _lerp(0.48, 0.42, lit), cmask * 0.65);
      } else {
        // lake reflection
        final ry = (0.62 - (v - 0.62) * 0.72).clamp(0.0, 0.62);
        final t = ry / 0.62;
        r = _lerp(0.05, 0.86, math.pow(t, 2.1).toDouble());
        g = _lerp(0.11, 0.44, math.pow(t, 2.4).toDouble());
        b = _lerp(0.28, 0.26, math.pow(t, 1.6).toDouble());
        final rip = _fbm(u * 9 + 4, v * 90, 5, oct: 3);
        final darken = 0.55 + 0.25 * rip;
        r *= darken;
        g *= darken;
        b *= darken;
        final sunPath = math.exp(-math.pow((u - 0.62) * 7.5, 2).toDouble());
        final glint = sunPath * (0.35 + 0.65 * _smooth(_fbm(u * 35, v * 160, 9, oct: 2)));
        r += glint * 0.75;
        g += glint * 0.5;
        b += glint * 0.22;
      }
      _put(im, x, y, r, g, b);
    }
  }
  // Mountain silhouettes near horizon (far lighter, near darker)
  final layers = <List<double>>[
    [0.545, 0.085, 0.34, 22, 0.95, 0.45, 0.28],
    [0.575, 0.075, 0.25, 31, 0.42, 0.22, 0.22],
    [0.598, 0.055, 0.16, 47, 0.11, 0.08, 0.12],
  ];
  for (var y = 0; y < (h * 0.63).round(); y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      for (final l in layers) {
        final line = _ridge(u, l[3].toInt(), l[0], l[1]);
        if (v > line && v < 0.622) {
          final haze = _clamp01((v - line) / 0.09);
          final p = im.getPixel(x, y);
          final r = _lerp(l[4], p.r / 255, haze * 0.55);
          final g = _lerp(l[5], p.g / 255, haze * 0.55);
          final b = _lerp(l[6], p.b / 255, haze * 0.55);
          _put(im, x, y, r, g, b);
        }
      }
    }
  }
  // foreground dark shore
  for (var y = (h * 0.93).round(); y < h; y++) {
    for (var x = 0; x < w; x++) {
      final line = 0.955 + 0.02 * _noise(x / 180, 3, 99);
      if (y / h > line) {
        final p = im.getPixel(x, y);
        _put(im, x, y, p.r / 255 * 0.16, p.g / 255 * 0.14, p.b / 255 * 0.16);
      }
    }
  }
  // tiny birds
  for (var i = 0; i < 7; i++) {
    final bx = 520 + rnd.nextInt(520), by = 260 + rnd.nextInt(180);
    for (var d = -4; d <= 4; d++) {
      _blend(im, bx + d, by + (d.abs() ~/ 2), 0.08, 0.06, 0.1, 0.75);
    }
  }
  File('assets/samples/sunset.jpg').writeAsBytesSync(img.encodeJpg(im, quality: 86));
}

void astro() {
  const w = 1920, h = 1280;
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      // Night sky gradient
      double r = _lerp(0.015, 0.06, v), g = _lerp(0.03, 0.12, v), b = _lerp(0.10, 0.22, v);
      // Milky Way band: diagonal from lower-left to upper-right
      final band = (u * 0.9 + v * 0.75 - 0.72);
      final core = math.exp(-math.pow((u - 0.42) * 3.1, 2).toDouble() - math.pow((v - 0.46) * 4.0, 2).toDouble());
      final width = 0.105 + 0.045 * core;
      final mw = math.exp(-math.pow(band / width, 2).toDouble());
      final dust = _fbm(u * 7 + 2, v * 7 - 1, 21, oct: 5);
      final dustDark = _smooth(_clamp01((_fbm(u * 11 - 4, v * 11 + 3, 31, oct: 4) - 0.48) * 4));
      final glow = mw * (0.45 + 0.55 * dust) * (1 - dustDark * 0.72 * mw) * (0.45 + core * 0.9);
      r += glow * 0.36 + core * 0.10;
      g += glow * 0.38 + core * 0.08;
      b += glow * 0.52 + core * 0.07;
      // horizon light pollution
      final lp = math.exp(-math.pow((1 - v) * 5.0, 2).toDouble()) * 0.16;
      r += lp * 0.9;
      g += lp * 0.62;
      b += lp * 0.32;
      _put(im, x, y, r, g, b);
    }
  }
  final rnd = math.Random(42);
  _addStars(im, rnd, 5200, 1.0);
  // clustered stars along the band
  for (var i = 0; i < 2600; i++) {
    final t = rnd.nextDouble();
    final u = t;
    final base = 0.72 - u * 0.9;
    final v = (base + (rnd.nextDouble() - 0.5) * 0.22) / 0.75;
    if (v < 0 || v > 0.78) continue;
    final x = (u * w).clamp(0, w - 1).toInt();
    final y = (v * h).clamp(0, h - 1).toInt();
    final a = 0.25 + rnd.nextDouble() * 0.6;
    _blend(im, x, y, 0.9, 0.94, 1.0, a);
  }
  // mountain silhouette + lake
  for (var y = (h * 0.72).round(); y < h; y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      final line = _ridge(u, 77, 0.775, 0.11);
      if (v > line && v < 0.82) {
        final p = im.getPixel(x, y);
        _put(im, x, y, p.r / 255 * 0.15 + 0.008, p.g / 255 * 0.17 + 0.01, p.b / 255 * 0.22 + 0.02);
      } else if (v >= 0.82) {
        final p = im.getPixel(x, ((0.82 - (v - 0.82) * 0.55) * h).round().clamp(0, h - 1));
        final shimmer = 0.42 + 0.16 * _fbm(u * 70, v * 140, 5, oct: 2);
        _put(im, x, y, p.r / 255 * shimmer, p.g / 255 * shimmer, p.b / 255 * shimmer);
      }
    }
  }
  // glowing tent
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = x - 0.24 * w, dy = y - 0.855 * h;
      if (dy < 0) continue;
      final widthAt = (dy / 58) * 52;
      if (dx.abs() < widthAt) {
        final a = 1 - (dy / 58).clamp(0.0, 1.0) * 0.45;
        final dist = math.sqrt(math.pow(dx / 260, 2) + math.pow(dy / 190, 2));
        final halo = math.exp(-dist * 3.2) * 0.35;
        final p = im.getPixel(x, y);
        _put(im, x, y, p.r / 255 + halo * 1.0 + a * 0.32, p.g / 255 + halo * 0.52 + a * 0.2, p.b / 255 + halo * 0.16 + a * 0.06);
      }
    }
  }
  File('assets/samples/astro.jpg').writeAsBytesSync(img.encodeJpg(im, quality: 86));
}

void alpine() {
  const w = 1600, h = 2000;
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      double r, g, b;
      if (v < 0.62) {
        final t = v / 0.62;
        r = _lerp(0.16, 0.62, math.pow(t, 1.5).toDouble());
        g = _lerp(0.42, 0.82, math.pow(t, 1.3).toDouble());
        b = _lerp(0.80, 0.95, t);
        final cl = _fbm(u * 3.6 + 1, v * 6.5, 13, oct: 5);
        final c = _smooth(_clamp01((cl - 0.5) * 4.2)) * (1 - t * 0.3);
        r = _lerp(r, 0.98, c * 0.85);
        g = _lerp(g, 0.98, c * 0.85);
        b = _lerp(b, 0.99, c * 0.85);
      } else if (v < 0.70) {
        // lake
        final t = (v - 0.62) / 0.08;
        r = _lerp(0.10, 0.18, t);
        g = _lerp(0.45, 0.56, t);
        b = _lerp(0.62, 0.70, t);
        final rip = _fbm(u * 28, v * 140, 8, oct: 3);
        final k = 0.9 + 0.2 * rip;
        r *= k; g *= k; b *= k;
      } else {
        final t = (v - 0.70) / 0.30;
        r = _lerp(0.10, 0.22, t);
        g = _lerp(0.26, 0.38, t);
        b = _lerp(0.22, 0.24, t);
        final n = _fbm(u * 22, v * 30, 55, oct: 3);
        r += (n - 0.5) * 0.14;
        g += (n - 0.5) * 0.2;
        b += (n - 0.5) * 0.08;
      }
      _put(im, x, y, r, g, b);
    }
  }
  // snowy mountain range
  for (var y = (h * 0.30).round(); y < (h * 0.64).round(); y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      final far = _ridge(u, 3, 0.47, 0.17);
      final mid = _ridge(u, 9, 0.535, 0.14);
      final near = _ridge(u, 15, 0.60, 0.08);
      if (v > far && v < 0.62) {
        final p = im.getPixel(x, y);
        final slope = _fbm(u * 12, v * 20, 3, oct: 4);
        final snow = _clamp01((0.52 - v) * 5.5) * (0.55 + 0.45 * slope);
        final rock = 0.24 + 0.2 * slope;
        _put(im, x, y, _lerp(0.27 + rock * 0.25, 0.97, snow), _lerp(0.32 + rock * 0.22, 0.98, snow), _lerp(0.44 + rock * 0.25, 1.0, snow));
      }
      if (v > mid && v < 0.62) {
        final slope = _fbm(u * 9 + 3, v * 15, 23, oct: 4);
        final snow = _clamp01((0.585 - v) * 7) * (0.4 + 0.6 * slope);
        final shade = _clamp01((v - mid) * 9) * 0.45;
        _put(im, x, y, _lerp(0.30 + shade * 0.3, 0.93, snow), _lerp(0.36 + shade * 0.35, 0.95, snow), _lerp(0.5 + shade * 0.45, 1.0, snow));
      }
      if (v > near && v < 0.64) {
        final slope = _fbm(u * 16, v * 22, 33, oct: 4);
        _put(im, x, y, 0.13 + slope * 0.14, 0.25 + slope * 0.16, 0.24 + slope * 0.12);
      }
    }
  }
  // pine trees foreground
  final rnd = math.Random(3);
  for (var i = 0; i < 46; i++) {
    final tx = rnd.nextInt(w);
    final th = 160 + rnd.nextInt(240);
    final ty = (h * 0.72 + rnd.nextInt(120)).round();
    final half = 22 + rnd.nextInt(22);
    for (var y = ty - th; y < ty + 90; y++) {
      for (var x = tx - half; x < tx + half; x++) {
        if (x < 0 || x >= w || y < 0 || y >= h) continue;
        final t = (y - (ty - th)) / th;
        if (t < 0) continue;
        final wAt = t < 1 ? (half * t * 0.85) : half * 0.3;
        if ((x - tx).abs() < wAt) {
          final p = im.getPixel(x, y);
          _put(im, x, y, p.r / 255 * 0.28 + 0.02, p.g / 255 * 0.42 + 0.04, p.b / 255 * 0.32 + 0.02);
        }
      }
    }
  }
  File('assets/samples/alpine.jpg').writeAsBytesSync(img.encodeJpg(im, quality: 86));
}

void pano() {
  const w = 2400, h = 1000;
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      double r, g, b;
      if (v < 0.60) {
        final t = v / 0.60;
        r = _lerp(0.09, 0.98, math.pow(t, 1.9).toDouble());
        g = _lerp(0.25, 0.58, math.pow(t, 2.2).toDouble());
        b = _lerp(0.55, 0.30, math.pow(t, 1.4).toDouble());
        final sx = 0.26, sy = 0.555;
        final d = math.sqrt(math.pow((u - sx) * 2.4, 2) + math.pow(v - sy, 2));
        final glow = math.exp(-d * 16) * 0.95 + math.exp(-d * 4) * 0.32;
        r += glow; g += glow * 0.68; b += glow * 0.25;
        final cl = _fbm(u * 8 + 2, v * 16, 3, oct: 5);
        final cm = _smooth(_clamp01((cl - 0.53) * 4.5)) * (1 - t * 0.4) * 0.7;
        r = _lerp(r, 1.0, cm * 0.75); g = _lerp(g, 0.66, cm * 0.65); b = _lerp(b, 0.5, cm * 0.6);
      } else if (v < 0.72) {
        final t = (v - 0.60) / 0.12;
        r = _lerp(0.18, 0.10, t); g = _lerp(0.2, 0.11, t); b = _lerp(0.26, 0.15, t);
      } else {
        final t = (v - 0.72) / 0.28;
        final n = _fbm(u * 40, v * 30, 7, oct: 4);
        r = _lerp(0.16, 0.05, t) + (n - 0.5) * 0.12;
        g = _lerp(0.19, 0.07, t) + (n - 0.5) * 0.12;
        b = _lerp(0.10, 0.05, t) + (n - 0.5) * 0.07;
      }
      _put(im, x, y, r, g, b);
    }
  }
  for (var y = (h * 0.3).round(); y < (h * 0.73).round(); y++) {
    final v = y / h;
    for (var x = 0; x < w; x++) {
      final u = x / w;
      final far = _ridge(u, 71, 0.50, 0.14);
      final mid = _ridge(u, 72, 0.585, 0.10);
      final near = _ridge(u, 73, 0.66, 0.07);
      if (v > far && v < 0.72) {
        final p = im.getPixel(x, y);
        final k = _clamp01((v - far) * 7);
        _put(im, x, y, _lerp(0.62, p.r / 255 * 0.55, k), _lerp(0.36, p.g / 255 * 0.45, k), _lerp(0.38, p.b / 255 * 0.55, k));
      }
      if (v > mid && v < 0.72) {
        final sl = _fbm(u * 30, v * 24, 9, oct: 3);
        _put(im, x, y, 0.17 + sl * 0.12, 0.13 + sl * 0.1, 0.17 + sl * 0.12);
      }
      if (v > near && v < 0.74) {
        final sl = _fbm(u * 45, v * 30, 19, oct: 3);
        _put(im, x, y, 0.06 + sl * 0.07, 0.06 + sl * 0.06, 0.08 + sl * 0.08);
      }
    }
  }
  File('assets/samples/pano.jpg').writeAsBytesSync(img.encodeJpg(im, quality: 86));
}

void main() {
  Directory('assets/samples/pano').createSync(recursive: true);
  final sw = Stopwatch()..start();
  sunset();
  astro();
  alpine();
  pano();
  print('Samples generated in ${sw.elapsedMilliseconds} ms');
  for (final f in Directory('assets/samples').listSync().whereType<File>()) {
    print('${f.path}  ${(f.lengthSync() / 1024).round()} KB');
  }
}
