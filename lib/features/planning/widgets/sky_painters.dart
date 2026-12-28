import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/math/astro_math.dart';
import '../../../core/theme/app_theme.dart';

/// Rectilinear projection of horizontal coordinates (azimuth/elevation) onto a
/// normalized screen rect (0..1). Returns null when behind the camera.
Offset? projectHoriz(double az, double el, double centerAz, double centerEl, double hfovDeg, double aspect) {
  final dAz = wrap180(az - centerAz) * deg2rad;
  if (dAz.abs() > 1.42) return null;
  final halfH = math.tan(hfovDeg * deg2rad / 2);
  final halfV = halfH / (aspect <= 0 ? 1 : aspect);
  final tx = math.tan(dAz) / halfH;
  final ty = math.tan((el - centerEl).clamp(-82.0, 86.0) * deg2rad) / halfV;
  return Offset(0.5 + tx * 0.5, 0.5 - ty * 0.5);
}

Offset? _toPx(Offset? n, Size size, {double margin = 0.35}) {
  if (n == null) return null;
  if (n.dx < -margin || n.dx > 1 + margin || n.dy < -margin || n.dy > 1 + margin) return null;
  return Offset(n.dx * size.width, n.dy * size.height);
}

class SkyArcPoint {
  final double az, el;
  final int minutes;
  const SkyArcPoint(this.az, this.el, this.minutes);
}

/// Deterministic faint star field (equatorial J2000) used behind the bright
/// star catalogue to give the night AR & star map a dense sky.
final List<Star> faintStars = _generateFaintStars();

List<Star> _generateFaintStars() {
  final rnd = math.Random(11);
  final out = <Star>[];
  for (var i = 0; i < 520; i++) {
    final u = rnd.nextDouble();
    final v = rnd.nextDouble();
    final dec = math.asin(2 * u - 1) * 180 / math.pi;
    final ra = v * 360;
    final mag = 2.7 + rnd.nextDouble() * 2.8;
    out.add(Star('f$i', ra, dec, mag));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Day sky painter (Day AR)
// ---------------------------------------------------------------------------
class DaySkyPainter extends CustomPainter {
  final List<SkyArcPoint> arc;
  final double currentAz, currentEl;
  final double centerAz, centerEl;
  final double hfovDeg;
  final double? sunriseAz, sunsetAz;
  final int? sunriseMin, sunsetMin;
  final bool showLabels;
  final bool drawBackground;

  DaySkyPainter({
    required this.arc,
    required this.currentAz,
    required this.currentEl,
    required this.centerAz,
    required this.centerEl,
    this.hfovDeg = 72,
    this.sunriseAz,
    this.sunsetAz,
    this.sunriseMin,
    this.sunsetMin,
    this.showLabels = true,
    this.drawBackground = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final aspect = size.width / size.height;
    // ---- sky gradient keyed to the current sun elevation
    final e = currentEl;
    final top = 8.0 <= e
        ? const Color(0xFF1F5FA8)
        : const Color(0xFF040916);
    Color mid, horizon, groundTop;
    if (e >= 8) {
      mid = const Color(0xFF4E94D8);
      horizon = const Color(0xFFA7D3F4);
      groundTop = const Color(0xFF3B4A3B);
    } else if (e >= -8) {
      final t = ((e + 8) / 16).clamp(0.0, 1.0);
      mid = Color.lerp(const Color(0xFF8A3B2E), const Color(0xFF4E94D8), t)!;
      horizon = Color.lerp(const Color(0xFFF5A04A), const Color(0xFFA7D3F4), t)!;
      groundTop = Color.lerp(const Color(0xFF221E24), const Color(0xFF3B4A3B), t)!;
    } else {
      mid = const Color(0xFF0A1428);
      horizon = const Color(0xFF1B2C4A);
      groundTop = const Color(0xFF0B1118);
    }
    final p0 = _toPx(projectHoriz(centerAz, 0, centerAz, centerEl, hfovDeg, aspect), size, margin: 3) ??
        Offset(size.width / 2, size.height * 0.7);
    final horizonY = p0.dy.clamp(-size.height, size.height * 1.4).toDouble();
    if (drawBackground) {
      final skyPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, mid, horizon],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromLTRB(0, 0, size.width, math.max(40, horizonY)));
      canvas.drawRect(Rect.fromLTRB(0, 0, size.width, math.max(0, horizonY)), skyPaint);
      // ground
      final gRect = Rect.fromLTRB(0, horizonY, size.width, size.height);
      if (gRect.height > 0) {
        canvas.drawRect(
          gRect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [groundTop, const Color(0xFF07090C)],
            ).createShader(gRect),
        );
        canvas.drawLine(
          Offset(0, horizonY),
          Offset(size.width, horizonY),
          Paint()
            ..color = const Color(0x55FFFFFF)
            ..strokeWidth = 1,
        );
      }
      // stars at night
      if (e < -4) {
        final starPaint = Paint()..color = Colors.white.withValues(alpha: ((e + 12) / 8).clamp(0.0, 0.9));
        final rnd = math.Random(5);
        for (var i = 0; i < 140; i++) {
          final x = rnd.nextDouble() * size.width;
          final y = rnd.nextDouble() * math.max(1, horizonY) * 0.95;
          canvas.drawCircle(Offset(x, y), rnd.nextDouble() * 1.1 + 0.2, starPaint);
        }
      }
    }

    // ---- sun path polyline
    final pathPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = AppColors.amber.withValues(alpha: 0.55);
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = AppColors.amber.withValues(alpha: 0.12);
    Offset? prev;
    for (final p in arc) {
      final pt = _toPx(projectHoriz(p.az, p.el, centerAz, centerEl, hfovDeg, aspect), size, margin: 1.2);
      if (pt != null && prev != null) {
        canvas.drawLine(prev, pt, glowPaint);
        canvas.drawLine(prev, pt, pathPaint);
      }
      prev = pt;
    }

    // ---- hourly markers
    for (final p in arc) {
      if (p.minutes % 60 != 0) continue;
      final pt = _toPx(projectHoriz(p.az, p.el, centerAz, centerEl, hfovDeg, aspect), size, margin: 0.12);
      if (pt == null) continue;
      final isDaylight = p.el > 0;
      canvas.drawCircle(pt, 3.6, Paint()..color = isDaylight ? AppColors.amber : const Color(0xFF64748B));
      canvas.drawCircle(pt, 1.6, Paint()..color = const Color(0xFF0A0C10));
      if (showLabels) {
        _label(canvas, '${(p.minutes ~/ 60).toString().padLeft(2, '0')}:00', pt + const Offset(-16, -17),
            const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(color: Colors.black, blurRadius: 3)]));
      }
    }

    // ---- sunrise / sunset horizon markers
    void horizonMarker(double? az, double? el, int? minutes, Color color, String prefix) {
      if (az == null || el == null) return;
      final pt = _toPx(projectHoriz(az, el, centerAz, centerEl, hfovDeg, aspect), size, margin: 0.15);
      if (pt == null) return;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2;
      canvas.drawLine(pt + const Offset(0, -16), pt + const Offset(0, 12), paint);
      canvas.drawCircle(pt, 5, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = color);
      if (showLabels) {
        _label(
            canvas,
            '$prefix ${minutes != null ? '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}' : ''} · ${az.round()}°',
            pt + const Offset(-42, -36),
            TextStyle(fontSize: 9.5, color: color, fontWeight: FontWeight.w800, shadows: const [Shadow(color: Colors.black, blurRadius: 4)]));
      }
    }

    horizonMarker(sunriseAz, 0, sunriseMin, const Color(0xFFFBBF24), '↑ Rise');
    horizonMarker(sunsetAz, 0, sunsetMin, const Color(0xFFFB923C), '↓ Set');

    // ---- the sun
    final sunPt = _toPx(projectHoriz(currentAz, currentEl, centerAz, centerEl, hfovDeg, aspect), size, margin: 0.3);
    if (sunPt != null && currentEl > -6) {
      final glowR = size.shortestSide * 0.26;
      canvas.drawCircle(
        sunPt,
        glowR,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFE7A3).withValues(alpha: 0.55),
            const Color(0xFFF59E0B).withValues(alpha: 0.18),
            Colors.transparent,
          ], stops: const [0.0, 0.35, 1.0]).createShader(Rect.fromCircle(center: sunPt, radius: glowR)),
      );
      canvas.drawCircle(sunPt, 15, Paint()..color = const Color(0xFFFFF3C4));
      canvas.drawCircle(sunPt, 11, Paint()..color = const Color(0xFFFFFBEA));
      // crosshair ring
      canvas.drawCircle(
          sunPt, 24, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = AppColors.amber.withValues(alpha: 0.85));
      if (showLabels) {
        _label(
          canvas,
          'SUN  ${currentEl.toStringAsFixed(1)}°  ·  AZ ${currentAz.round()}°',
          sunPt + const Offset(-56, 30),
          const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black, blurRadius: 4)]),
        );
      }
    }

    _compassStrip(canvas, size, aspect);
    _reticle(canvas, size, centerEl);
  }

  void _compassStrip(Canvas canvas, Size size, double aspect) {
    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..strokeWidth = 1.2;
    for (var az = 0; az < 360; az += 15) {
      final pt = _toPx(projectHoriz(az.toDouble(), 0, centerAz, centerEl, hfovDeg, aspect), size, margin: 0.02);
      if (pt == null) continue;
      final major = az % 45 == 0;
      canvas.drawLine(Offset(pt.dx, size.height - (major ? 22 : 12)), Offset(pt.dx, size.height - 4), basePaint);
      if (major) {
        final names = {0: 'N', 45: 'NE', 90: 'E', 135: 'SE', 180: 'S', 225: 'SW', 270: 'W', 315: 'NW'};
        _label(
          canvas,
          names[az] ?? '',
          Offset(pt.dx - 8, size.height - 38),
          TextStyle(
              fontSize: 11,
              fontWeight: az % 90 == 0 ? FontWeight.w900 : FontWeight.w600,
              color: az == 0 ? AppColors.amber : Colors.white,
              shadows: const [Shadow(color: Colors.black, blurRadius: 3)]),
        );
      }
    }
  }

  void _reticle(Canvas canvas, Size size, double centerEl) {
    final c = Offset(size.width / 2, size.height / 2);
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = 1.2;
    canvas.drawLine(c + const Offset(-12, 0), c + const Offset(-4, 0), p);
    canvas.drawLine(c + const Offset(4, 0), c + const Offset(12, 0), p);
    canvas.drawCircle(c, 2.2, Paint()..color = Colors.white.withValues(alpha: 0.7));
  }

  @override
  bool shouldRepaint(covariant DaySkyPainter old) =>
      old.centerAz != centerAz ||
      old.centerEl != centerEl ||
      old.currentAz != currentAz ||
      old.currentEl != currentEl ||
      old.arc != arc ||
      old.hfovDeg != hfovDeg;
}

void _label(Canvas canvas, String text, Offset pos, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, pos);
}

// ---------------------------------------------------------------------------
// Night sky painter (Night AR + Night Sky Map share this renderer)
// ---------------------------------------------------------------------------
class NightSkyPainter extends CustomPainter {
  final double centerAz; // heading in degrees
  final double centerEl; // pitch in degrees
  final double hfovDeg;
  final double lstDeg;
  final double latDeg;
  final DateTime utc;
  final double lngDeg;
  final bool showLabels;
  final bool showConstellations;
  final bool showMilkyWay;
  final bool showPlanets;
  final bool showMessier;
  final bool showEcliptic;
  final bool showHorizon;
  final double zoom; // 1 = default
  final bool drawBackground;

  NightSkyPainter({
    required this.centerAz,
    required this.centerEl,
    this.hfovDeg = 78,
    required this.lstDeg,
    required this.latDeg,
    required this.utc,
    required this.lngDeg,
    this.showLabels = true,
    this.showConstellations = true,
    this.showMilkyWay = true,
    this.showPlanets = true,
    this.showMessier = true,
    this.showEcliptic = true,
    this.showHorizon = true,
    this.zoom = 1,
    this.drawBackground = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final aspect = size.width / size.height;
    // Background gradient
    if (drawBackground) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF02040B), Color(0xFF071023), Color(0xFF0C1930)],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }
    Offset? px(double az, double el, {double margin = 0.25}) =>
        _toPx(projectHoriz(az, el, centerAz, centerEl, hfovDeg, aspect), size, margin: margin);

    // Galactic band
    if (showMilkyWay) {
      final band = milkyWayBandPoints();
      final segs = <List<Offset>>[];
      var current = <Offset>[];
      for (final ptRaDec in band) {
        final h = equatorialToHorizontal(ptRaDec[0], ptRaDec[1], lstDeg, latDeg);
        final p = px(h.azimuth, h.elevation, margin: 0.5);
        if (p != null) {
          current.add(p);
        } else {
          if (current.length > 1) segs.add(current);
          current = <Offset>[];
        }
      }
      if (current.length > 1) segs.add(current);
      final baseW = (22.0 / hfovDeg) * size.width;
      void strokeSegs(double width, Color color) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.35);
        for (final seg in segs) {
          final path = Path()..moveTo(seg.first.dx, seg.first.dy);
          for (var i = 1; i < seg.length; i++) {
            path.lineTo(seg[i].dx, seg[i].dy);
          }
          canvas.drawPath(path, paint);
        }
      }

      strokeSegs(baseW * 1.9, const Color(0x14A5B4FC));
      strokeSegs(baseW * 1.15, const Color(0x2A93A5E8));
      strokeSegs(baseW * 0.55, const Color(0x38C4B5FD));
      // bright galactic core glow
      final coreH = equatorialToHorizontal(galacticCoreRa, galacticCoreDec, lstDeg, latDeg);
      final corePt = px(coreH.azimuth, coreH.elevation, margin: 0.4);
      if (corePt != null) {
        final r = size.shortestSide * 0.3;
        canvas.drawCircle(
          corePt,
          r,
          Paint()
            ..shader = RadialGradient(colors: [
              const Color(0x66E9D5FF),
              const Color(0x33C4B5FD),
              Colors.transparent,
            ], stops: const [0.0, 0.4, 1.0]).createShader(Rect.fromCircle(center: corePt, radius: r)),
        );
        if (showLabels) {
          _label(canvas, 'GALACTIC CORE  ${coreH.elevation.toStringAsFixed(0)}°', corePt + const Offset(-48, 10),
              const TextStyle(fontSize: 9, color: Color(0xFFE9D5FF), fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black, blurRadius: 4)]));
        }
      }
    }

    // Ecliptic
    if (showEcliptic) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = AppColors.amber.withValues(alpha: 0.5);
      Offset? prev;
      for (var lon = 0.0; lon <= 360.0; lon += 6.0) {
        final eps = 23.4393 * deg2rad;
        final l = lon * deg2rad;
        final ra = wrap360(math.atan2(math.sin(l) * math.cos(eps), math.cos(l)) * 180 / math.pi);
        final dec = math.asin(math.sin(eps) * math.sin(l)) * 180 / math.pi;
        final h = equatorialToHorizontal(ra, dec, lstDeg, latDeg);
        final pt = px(h.azimuth, h.elevation, margin: 0.1);
        if (pt != null && prev != null) canvas.drawLine(prev, pt, paint);
        prev = pt;
      }
    }

    // Faint stars
    for (final s in faintStars) {
      final h = equatorialToHorizontal(s.ra, s.dec, lstDeg, latDeg);
      if (h.elevation < -3) continue;
      final pt = px(h.azimuth, h.elevation, margin: 0.02);
      if (pt == null) continue;
      final a = ((5.5 - s.mag) / 3.0).clamp(0.18, 0.85).toDouble();
      canvas.drawCircle(pt, 0.8 + (5.2 - s.mag) * 0.15, Paint()..color = Colors.white.withValues(alpha: a));
    }

    // Constellation lines
    final starH = <String, HorizontalPos>{};
    for (final s in brightStars) {
      starH[s.name] = equatorialToHorizontal(s.ra, s.dec, lstDeg, latDeg);
    }
    if (showConstellations) {
      final linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = AppColors.cyan.withValues(alpha: 0.34);
      for (final c in majorConstellations) {
        for (final pair in c.lines) {
          final a = starH[pair[0]], b = starH[pair[1]];
          if (a == null || b == null) continue;
          final pa = px(a.azimuth, a.elevation, margin: 0.1);
          final pb = px(b.azimuth, b.elevation, margin: 0.1);
          if (pa != null && pb != null) canvas.drawLine(pa, pb, linePaint);
        }
      }
    }

    // Bright stars
    for (final s in brightStars) {
      final h = starH[s.name]!;
      if (h.elevation < -2) continue;
      final pt = px(h.azimuth, h.elevation, margin: 0.02);
      if (pt == null) continue;
      final r = (1.5 + (2.4 - s.mag) * 0.85).clamp(1.1, 6.2).toDouble();
      if (s.mag < 1.2) {
        canvas.drawCircle(
          pt,
          r * 3.2,
          Paint()
            ..shader = RadialGradient(colors: [
              const Color(0x99FFFFFF),
              const Color(0x22BFDBFE),
              Colors.transparent,
            ]).createShader(Rect.fromCircle(center: pt, radius: r * 3.2)),
        );
      }
      final tint = s.name == 'Betelgeuse' || s.name == 'Antares' || s.name == 'Aldebaran'
          ? const Color(0xFFFFC9A8)
          : (s.name == 'Rigel' || s.name == 'Sirius' || s.name == 'Spica' ? const Color(0xFFD6E8FF) : Colors.white);
      canvas.drawCircle(pt, r, Paint()..color = tint);
      if (showLabels && s.mag < 1.62) {
        _label(
            canvas,
            s.name,
            pt + const Offset(7, -6),
            TextStyle(fontSize: 9.5, color: const Color(0xFFDCE9FF).withValues(alpha: 0.9), fontWeight: FontWeight.w600, shadows: const [Shadow(color: Colors.black, blurRadius: 3)]));
      }
    }

    // Constellation names
    if (showLabels && showConstellations) {
      for (final c in majorConstellations) {
        final star = starByName(c.lines.first[0]);
        if (star == null) continue;
        final h = starH[star.name];
        if (h == null) continue;
        final pt = px(h.azimuth, h.elevation, margin: 0.1);
        if (pt == null) continue;
        _label(
            canvas,
            c.name.toUpperCase(),
            pt + const Offset(0, -26),
            TextStyle(
                fontSize: 8.5,
                letterSpacing: 1.2,
                color: AppColors.cyan.withValues(alpha: 0.65),
                fontWeight: FontWeight.w700,
                shadows: const [Shadow(color: Colors.black, blurRadius: 3)]));
      }
    }

    // Messier deep-sky objects
    if (showMessier) {
      for (final m in messierObjects) {
        if (m.mag > 7.2) continue;
        final h = equatorialToHorizontal(m.ra, m.dec, lstDeg, latDeg);
        if (h.elevation < 0) continue;
        final pt = px(h.azimuth, h.elevation, margin: 0.02);
        if (pt == null) continue;
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = AppColors.pink.withValues(alpha: 0.8);
        canvas.drawCircle(pt, 5.5, paint);
        canvas.drawLine(pt + const Offset(-2, 0), pt + const Offset(2, 0), paint);
        canvas.drawLine(pt + const Offset(0, -2), pt + const Offset(0, 2), paint);
        if (showLabels && m.mag < 6.1) {
          _label(canvas, m.name.split(' ').first, pt + const Offset(8, -5),
              const TextStyle(fontSize: 8.5, color: Color(0xFFF9A8D4), fontWeight: FontWeight.w700, shadows: [Shadow(color: Colors.black, blurRadius: 3)]));
        }
      }
    }

    // Planets
    if (showPlanets) {
      for (final p in planetPositions(utc, latDeg, lngDeg)) {
        if (p.elevation < -1) continue;
        final pt = px(p.azimuth, p.elevation, margin: 0.02);
        if (pt == null) continue;
        canvas.drawCircle(pt, 11, Paint()..color = AppColors.amber.withValues(alpha: 0.16));
        canvas.drawCircle(pt, 3.6, Paint()..color = const Color(0xFFFFF1C1));
        if (showLabels) {
          _label(canvas, '${p.symbol} ${p.name}', pt + const Offset(9, -7),
              const TextStyle(fontSize: 10, color: AppColors.amber, fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black, blurRadius: 4)]));
        }
      }
    }

    // Horizon + compass
    if (showHorizon) {
      final horizonPath = Path();
      Offset? prev;
      for (var az = 0.0; az <= 360.0; az += 2.0) {
        final n = projectHoriz(az, 0, centerAz, centerEl, hfovDeg, aspect);
        if (n == null) {
          prev = null;
          continue;
        }
        final pt = Offset(n.dx * size.width, n.dy * size.height);
        if (prev != null) {
          horizonPath.moveTo(prev.dx, prev.dy);
          horizonPath.lineTo(pt.dx, pt.dy);
        }
        prev = pt;
      }
      canvas.drawPath(
          horizonPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = Colors.white.withValues(alpha: 0.3));
      // compass ticks
      for (var az = 0; az < 360; az += 15) {
        final p0 = px(az.toDouble(), 0, margin: 0);
        final p1 = px(az.toDouble(), az % 45 == 0 ? 3.2 : 1.6, margin: 0);
        if (p0 != null && p1 != null) {
          canvas.drawLine(p0, p1, Paint()..color = Colors.white.withValues(alpha: 0.55)..strokeWidth = 1.2);
        }
        if (az % 45 == 0) {
          final pt = px(az.toDouble(), -1.5, margin: 0);
          if (pt != null) {
            final names = {0: 'N', 45: 'NE', 90: 'E', 135: 'SE', 180: 'S', 225: 'SW', 270: 'W', 315: 'NW'};
            _label(
                canvas,
                names[az] ?? '',
                pt + const Offset(-8, 2),
                TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: az == 0 ? AppColors.amber : Colors.white,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 4)]));
          }
        }
      }
    }

    // center reticle
    final c = Offset(size.width / 2, size.height / 2);
    final rp = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.2;
    canvas.drawLine(c + const Offset(-12, 0), c + const Offset(-4, 0), rp);
    canvas.drawLine(c + const Offset(4, 0), c + const Offset(12, 0), rp);
    canvas.drawCircle(c, 2.2, Paint()..color = Colors.white.withValues(alpha: 0.6));
    if (showLabels) {
      _label(canvas, 'HDG ${(centerAz % 360).round().toString().padLeft(3, '0')}°  ALT ${centerEl.round()}°', const Offset(12, 12),
          TextStyle(fontSize: 9.5, color: Colors.white.withValues(alpha: 0.7), fontWeight: FontWeight.w700, shadows: const [Shadow(color: Colors.black, blurRadius: 3)]));
    }
  }

  @override
  bool shouldRepaint(covariant NightSkyPainter old) =>
      old.centerAz != centerAz ||
      old.centerEl != centerEl ||
      old.hfovDeg != hfovDeg ||
      old.lstDeg != lstDeg ||
      old.latDeg != latDeg ||
      old.utc != utc ||
      old.showLabels != showLabels ||
      old.showConstellations != showConstellations ||
      old.showMilkyWay != showMilkyWay ||
      old.showPlanets != showPlanets ||
      old.showMessier != showMessier ||
      old.showEcliptic != showEcliptic ||
      old.showHorizon != showHorizon;
}

// ---------------------------------------------------------------------------
// 360° dial (Sun Tracker)
// ---------------------------------------------------------------------------
class SunDialPainter extends CustomPainter {
  final double azimuth; // current object azimuth
  final double elevation;
  final double? sunriseAz, sunsetAz;
  final String label;
  final Color color;
  SunDialPainter({
    required this.azimuth,
    required this.elevation,
    this.sunriseAz,
    this.sunsetAz,
    this.label = 'Sun',
    this.color = AppColors.amber,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2 - 18;
    // rings
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0E131B));
    for (final f in [1.0, 0.66, 0.33]) {
      canvas.drawCircle(
          c,
          r * f,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = f == 1.0 ? 1.6 : 1.0
            ..color = f == 1.0 ? const Color(0xFF2E3746) : const Color(0xFF1F2733));
    }
    // cardinal + ticks
    const names = {0: 'N', 90: 'E', 180: 'S', 270: 'W'};
    for (var a = 0; a < 360; a += 15) {
      final rad = (a - 90) * deg2rad;
      final outer = Offset(c.dx + math.cos(rad) * r, c.dy + math.sin(rad) * r);
      final inner = Offset(c.dx + math.cos(rad) * (r - (a % 45 == 0 ? 9 : 5)), c.dy + math.sin(rad) * (r - (a % 45 == 0 ? 9 : 5)));
      canvas.drawLine(inner, outer, Paint()..color = const Color(0xFF3A4556)..strokeWidth = 1.2);
      if (a % 90 == 0) {
        final tp = TextPainter(
          text: TextSpan(text: names[a], style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.muted)),
          textDirection: TextDirection.ltr,
        )..layout();
        final lp = Offset(c.dx + math.cos(rad) * (r - 20), c.dy + math.sin(rad) * (r - 20));
        tp.paint(canvas, lp - Offset(tp.width / 2, tp.height / 2));
      }
    }
    // elevation rings labels
    final ep = TextPainter(
      text: const TextSpan(text: 'horizon', style: TextStyle(fontSize: 8.5, color: Color(0xFF5B6678))),
      textDirection: TextDirection.ltr,
    )..layout();
    ep.paint(canvas, Offset(c.dx + 4, c.dy - r - 2));
    // horizon line through center (azimuth axis)
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), Paint()..color = const Color(0xFF233042)..strokeWidth = 1);

    Offset posOf(double az, double el) {
      final rad = (az - 90) * deg2rad;
      final rr = r * (1 - el.clamp(-10.0, 90.0) / 90.0);
      return Offset(c.dx + math.cos(rad) * rr, c.dy + math.sin(rad) * rr);
    }

    // sunrise/sunset markers
    if (sunriseAz != null) {
      final p = posOf(sunriseAz!, 0);
      canvas.drawCircle(p, 5, Paint()..color = const Color(0xFFFBBF24));
      canvas.drawCircle(p, 9, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0x66FBBF24));
    }
    if (sunsetAz != null) {
      final p = posOf(sunsetAz!, 0);
      canvas.drawCircle(p, 5, Paint()..color = const Color(0xFFFB923C));
      canvas.drawCircle(p, 9, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0x66FB923C));
    }
    // line from center to object
    final obj = posOf(azimuth, elevation);
    canvas.drawLine(c, obj, Paint()..color = color.withValues(alpha: 0.35)..strokeWidth = 1.4);
    canvas.drawCircle(obj, 14, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawCircle(obj, 6, Paint()..color = color);
    // elevation text below dial center
    final tp = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(text: '$label  ', style: const TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w600)),
          TextSpan(text: '${elevation.toStringAsFixed(1)}°', style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w800)),
          TextSpan(text: '  AZ ${azimuth.round()}°', style: const TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w600)),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2 + 16));
    // center dot
    canvas.drawCircle(c, 3, Paint()..color = const Color(0xFF3A4556));
  }

  @override
  bool shouldRepaint(covariant SunDialPainter old) =>
      old.azimuth != azimuth || old.elevation != elevation || old.sunriseAz != sunriseAz || old.sunsetAz != sunsetAz || old.label != label;
}

// ---------------------------------------------------------------------------
// Moon phase icon
// ---------------------------------------------------------------------------
class MoonPhaseIcon extends StatelessWidget {
  final double phaseCycle; // 0 new, 0.5 full
  final double size;
  const MoonPhaseIcon({super.key, required this.phaseCycle, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _MoonPainter(phaseCycle)));
  }
}

class _MoonPainter extends CustomPainter {
  final double phase;
  _MoonPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2 - 1;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1D2636));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF3A4556));
    final k = math.cos(phase * 2 * math.pi);
    final illum = (1 - k) / 2;
    if (illum < 0.015) return;
    final waxing = phase < 0.5;
    canvas.save();
    if (!waxing) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final rx = (k.abs() * r).clamp(0.01, r).toDouble();
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..arcToPoint(Offset(c.dx, c.dy + r), radius: Radius.circular(r), clockwise: true);
    if (k > 0) {
      // crescent: inner ellipse bulges into the lit side
      path.arcToPoint(Offset(c.dx, c.dy - r), radius: Radius.elliptical(rx, r), clockwise: false);
    } else {
      // gibbous: ellipse bulges across the dark side
      path.arcToPoint(Offset(c.dx, c.dy - r), radius: Radius.elliptical(rx, r), clockwise: true);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFE8ECF5));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MoonPainter oldDelegate) => oldDelegate.phase != phase;
}

/// Compact 24h light strip: shows day / night and marks the current time.
class DayBarPainter extends CustomPainter {
  final int sunriseMin; // minutes of local solar day, -1 if none
  final int sunsetMin;
  final int nowMin;
  DayBarPainter({required this.sunriseMin, required this.sunsetMin, required this.nowMin});

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, size.height * 0.3, size.width, size.height * 0.4), const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), Paint()..color = const Color(0xFF0B1426));
    if (sunriseMin >= 0 && sunsetMin >= 0 && sunsetMin > sunriseMin) {
      final x0 = sunriseMin / 1440 * size.width;
      final x1 = sunsetMin / 1440 * size.width;
      canvas.drawRect(
          Rect.fromLTRB(x0, 0, x1, size.height),
          Paint()
            ..shader = const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFF38BDF8), Color(0xFFF59E0B)]).createShader(Rect.fromLTRB(x0, 0, x1, size.height)));
      // golden/blue hour tints
      canvas.drawRect(Rect.fromLTRB(x0, 0, x0 + 26, size.height), Paint()..color = const Color(0x55FB923C));
      canvas.drawRect(Rect.fromLTRB(x1 - 26, 0, x1, size.height), Paint()..color = const Color(0x55FB923C));
    }
    canvas.restore();
    final x = nowMin / 1440 * size.width;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()..color = Colors.white..strokeWidth = 2);
    canvas.drawCircle(Offset(x, size.height / 2), 4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant DayBarPainter old) => old.nowMin != nowMin || old.sunriseMin != sunriseMin || old.sunsetMin != sunsetMin;
}
