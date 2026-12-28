import 'dart:math' as math;
import 'dart:ui' show Offset;

/// The three Lightroom-style local mask shapes supported by Zora Studio.
enum MaskKind { linear, radial, brush }

/// Human readable (untranslated) name of a mask kind, used for default mask
/// names ("Linear 1", "Radial 2", …) and list icons.
String maskKindLabel(MaskKind k) {
  switch (k) {
    case MaskKind.linear:
      return 'Linear';
    case MaskKind.radial:
      return 'Radial';
    case MaskKind.brush:
      return 'Brush';
  }
}

/// Default placement (normalized image coordinates) when a mask is created
/// from the Masking panel.
List<Offset> defaultMaskPoints(MaskKind kind) {
  switch (kind) {
    case MaskKind.linear:
      // Gradient starts at the bottom (no effect) and is fully active at the
      // top edge — a natural sky / background placement the user can drag.
      return const [Offset(0.5, 0.96), Offset(0.5, 0.56)];
    case MaskKind.radial:
      return const [Offset(0.5, 0.5), Offset(0.68, 0.5)];
    case MaskKind.brush:
      return const [];
  }
}

/// Local adjustments applied only where a mask is active. Immutable value
/// object; ranges mirror the global tools so the panel feels familiar.
class MaskAdjust {
  final double exposure; // -2..2 EV
  final double contrast; // -100..100
  final double highlights; // -100..100
  final double shadows; // -100..100
  final double temp; // -100..100 (cool -> warm)
  final double tint; // -100..100 (magenta -> green)
  final double saturation; // -100..100
  final double vibrance; // -100..100
  final double clarity; // -100..100
  final double dehaze; // -100..100

  const MaskAdjust({
    this.exposure = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.temp = 0,
    this.tint = 0,
    this.saturation = 0,
    this.vibrance = 0,
    this.clarity = 0,
    this.dehaze = 0,
  });

  static const MaskAdjust none = MaskAdjust();

  bool get isIdentity =>
      exposure == 0 &&
      contrast == 0 &&
      highlights == 0 &&
      shadows == 0 &&
      temp == 0 &&
      tint == 0 &&
      saturation == 0 &&
      vibrance == 0 &&
      clarity == 0 &&
      dehaze == 0;

  MaskAdjust copyWith({
    double? exposure,
    double? contrast,
    double? highlights,
    double? shadows,
    double? temp,
    double? tint,
    double? saturation,
    double? vibrance,
    double? clarity,
    double? dehaze,
  }) {
    return MaskAdjust(
      exposure: exposure ?? this.exposure,
      contrast: contrast ?? this.contrast,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      temp: temp ?? this.temp,
      tint: tint ?? this.tint,
      saturation: saturation ?? this.saturation,
      vibrance: vibrance ?? this.vibrance,
      clarity: clarity ?? this.clarity,
      dehaze: dehaze ?? this.dehaze,
    );
  }

  Map<String, dynamic> toJson() => {
        'exposure': exposure,
        'contrast': contrast,
        'highlights': highlights,
        'shadows': shadows,
        'temp': temp,
        'tint': tint,
        'saturation': saturation,
        'vibrance': vibrance,
        'clarity': clarity,
        'dehaze': dehaze,
      };

  static double _d(dynamic v, [double fallback = 0]) => v is num ? v.toDouble() : fallback;

  factory MaskAdjust.fromJson(Map<String, dynamic>? json) {
    if (json == null) return none;
    double ev(dynamic v) => _d(v).clamp(-3.0, 3.0).toDouble();
    double pct(dynamic v) => _d(v).clamp(-100.0, 100.0).toDouble();
    return MaskAdjust(
      exposure: ev(json['exposure']),
      contrast: pct(json['contrast']),
      highlights: pct(json['highlights']),
      shadows: pct(json['shadows']),
      temp: pct(json['temp']),
      tint: pct(json['tint']),
      saturation: pct(json['saturation']),
      vibrance: pct(json['vibrance']),
      clarity: pct(json['clarity']),
      dehaze: pct(json['dehaze']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MaskAdjust &&
      other.exposure == exposure &&
      other.contrast == contrast &&
      other.highlights == highlights &&
      other.shadows == shadows &&
      other.temp == temp &&
      other.tint == tint &&
      other.saturation == saturation &&
      other.vibrance == vibrance &&
      other.clarity == clarity &&
      other.dehaze == dehaze;

  @override
  int get hashCode => Object.hash(exposure, contrast, highlights, shadows, temp, tint, saturation, vibrance, clarity, dehaze);
}

/// One local mask layer: geometry ([kind], [points], [radius], [feather],
/// [inverted], [opacity]) plus the local adjustments applied inside it.
///
/// Points are stored normalized to the image (0..1 on both axes) so a mask
/// survives any preview / export resolution. Linear: `[start, end]` (no effect
/// at start, full effect at end). Radial: `[center, radiusPoint]`. Brush: the
/// painted stroke points; [radius] is the brush radius as a fraction of the
/// image height.
class MaskLayer {
  final String id;
  final String name;
  final MaskKind kind;
  final bool inverted;
  final bool enabled;
  final double opacity; // 0..100
  final double feather; // 0..100
  final double radius; // brush radius, fraction of image height
  final List<Offset> points;
  final MaskAdjust adjust;

  const MaskLayer({
    required this.id,
    required this.name,
    required this.kind,
    this.inverted = false,
    this.enabled = true,
    this.opacity = 100,
    this.feather = 50,
    this.radius = 0.06,
    this.points = const [],
    this.adjust = MaskAdjust.none,
  });

  /// True when the geometry can produce a visible selection at all.
  bool get hasShape => kind == MaskKind.brush ? points.isNotEmpty : points.length >= 2;

  /// True when this layer changes pixels (enabled with at least one local slider).
  bool get isEffective => enabled && !adjust.isIdentity && hasShape;

  MaskLayer copyWith({
    String? name,
    bool? inverted,
    bool? enabled,
    double? opacity,
    double? feather,
    double? radius,
    List<Offset>? points,
    MaskAdjust? adjust,
  }) {
    return MaskLayer(
      id: id,
      name: name ?? this.name,
      kind: kind,
      inverted: inverted ?? this.inverted,
      enabled: enabled ?? this.enabled,
      opacity: opacity ?? this.opacity,
      feather: feather ?? this.feather,
      radius: radius ?? this.radius,
      points: points ?? this.points,
      adjust: adjust ?? this.adjust,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'inverted': inverted,
        'enabled': enabled,
        'opacity': opacity,
        'feather': feather,
        'radius': radius,
        'points': [
          for (final p in points) [p.dx, p.dy],
        ],
        'adj': adjust.toJson(),
      };

  /// Lenient parser: malformed layers are skipped instead of corrupting the
  /// whole edit, and older drafts without masks simply produce an empty list.
  static MaskLayer? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    MaskKind kind = MaskKind.linear;
    switch (raw['kind']?.toString()) {
      case 'radial':
        kind = MaskKind.radial;
        break;
      case 'brush':
        kind = MaskKind.brush;
        break;
      default:
        kind = MaskKind.linear;
    }
    final pts = <Offset>[];
    final rawPts = raw['points'];
    if (rawPts is List) {
      for (final p in rawPts) {
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
          pts.add(Offset(
            (p[0] as num).toDouble().clamp(0.0, 1.0).toDouble(),
            (p[1] as num).toDouble().clamp(0.0, 1.0).toDouble(),
          ));
        }
      }
    }
    List<Offset> points;
    if (kind == MaskKind.brush) {
      points = pts;
    } else if (pts.length >= 2) {
      points = pts;
      if (kind == MaskKind.linear && (points[0] - points[1]).distance < 1e-5) {
        points = defaultMaskPoints(MaskKind.linear);
      }
      if (kind == MaskKind.radial && (points[0] - points[1]).distance < 1e-5) {
        points = defaultMaskPoints(MaskKind.radial);
      }
    } else {
      points = defaultMaskPoints(kind);
    }
    final name = (raw['name']?.toString() ?? '').trim();
    final adjustRaw = raw['adj'];
    final adjust = adjustRaw is Map
        ? MaskAdjust.fromJson(Map<String, dynamic>.from(adjustRaw))
        : MaskAdjust.none;
    final radius = raw['radius'] is num ? (raw['radius'] as num).toDouble().clamp(0.005, 0.6).toDouble() : 0.06;
    return MaskLayer(
      id: id,
      name: name.isEmpty ? maskKindLabel(kind) : name,
      kind: kind,
      inverted: raw['inverted'] == true,
      enabled: raw['enabled'] != false,
      opacity: raw['opacity'] is num ? (raw['opacity'] as num).toDouble().clamp(0.0, 100.0).toDouble() : 100,
      feather: raw['feather'] is num ? (raw['feather'] as num).toDouble().clamp(0.0, 100.0).toDouble() : 50,
      radius: radius,
      points: points,
      adjust: adjust,
    );
  }
}

double _smooth(double t) {
  final c = t <= 0 ? 0.0 : (t >= 1 ? 1.0 : t);
  return c * c * (3 - 2 * c);
}

/// Interpolated brush dabs (normalized image coordinates) along the painted
/// stroke. [aspect] is image width / height so spacing stays circular on any
/// crop ratio.
List<Offset> brushStamps(MaskLayer m, double aspect) {
  final pts = m.points;
  if (pts.isEmpty) return const [];
  final spacing = math.max(m.radius * 0.4, 0.002);
  final out = <Offset>[pts.first];
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    final dx = (b.dx - a.dx) * aspect, dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    final n = math.max(1, (dist / spacing).ceil());
    for (var k = 1; k <= n; k++) {
      final t = k / n;
      out.add(Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t));
    }
  }
  return out;
}

/// Geometric coverage (0..1) of a linear or radial mask before invert/opacity.
double maskRawWeight(MaskLayer m, double x, double y, double w, double h) {
  if (m.points.length < 2) return 0;
  if (m.kind == MaskKind.linear) {
    final ax = m.points[0].dx * w, ay = m.points[0].dy * h;
    final dx = (m.points[1].dx - m.points[0].dx) * w;
    final dy = (m.points[1].dy - m.points[0].dy) * h;
    final len2 = dx * dx + dy * dy;
    if (len2 < 1e-3) return 0;
    return _smooth(((x - ax) * dx + (y - ay) * dy) / len2);
  }
  if (m.kind == MaskKind.radial) {
    final cx = m.points[0].dx * w, cy = m.points[0].dy * h;
    final rx = (m.points[1].dx - m.points[0].dx) * w;
    final ry = (m.points[1].dy - m.points[0].dy) * h;
    final r = math.sqrt(rx * rx + ry * ry);
    if (r < 1e-3) return 0;
    final ddx = x - cx, ddy = y - cy;
    final d = math.sqrt(ddx * ddx + ddy * ddy) / r;
    if (d >= 1) return 0;
    final inner = 1 - m.feather.clamp(0.0, 100.0) / 100.0;
    if (d <= inner) return 1;
    return 1 - _smooth((d - inner) / math.max(1e-4, 1 - inner));
  }
  return 0;
}

/// Geometric coverage of a brush mask at one pixel.
double brushWeightAt(List<Offset> stamps, double radius, double feather, double x, double y, double w, double h) {
  if (stamps.isEmpty) return 0;
  final rPx = radius * h;
  if (rPx <= 0) return 0;
  final inner = rPx * (1 - feather.clamp(0.0, 100.0) / 100.0);
  var best = 0.0;
  for (final s in stamps) {
    final dx = x - s.dx * w, dy = y - s.dy * h;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d >= rPx) continue;
    final v = d <= inner ? 1.0 : 1 - _smooth((d - inner) / math.max(1e-4, rPx - inner));
    if (v > best) {
      best = v;
      if (best >= 0.999) break;
    }
  }
  return best;
}

/// Final 0..1 mask weight (geometry + invert + opacity) at a pixel. Used by
/// tests and the overlay; the CPU renderer rasterizes brush layers for speed.
double maskWeightAt(MaskLayer m, double x, double y, double w, double h) {
  final raw = m.kind == MaskKind.brush
      ? brushWeightAt(brushStamps(m, w / h), m.radius, m.feather, x, y, w, h)
      : maskRawWeight(m, x, y, w, h);
  final v = m.inverted ? 1 - raw : raw;
  return v * m.opacity.clamp(0.0, 100.0) / 100.0;
}
