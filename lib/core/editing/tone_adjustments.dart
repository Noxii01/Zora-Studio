import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'masks.dart';

export 'masks.dart';

/// One non-destructive spot-heal dab. [x] / [y] are normalized to the cropped
/// output frame (0..1), [radius] is a fraction of the shorter output side and
/// [strength] (0..100) controls how much of the dab is blended in. Healed
/// pixels borrow colour from the ring of untouched pixels around the dab.
class HealSpot {
  final double x;
  final double y;
  final double radius;
  final double strength;

  const HealSpot({
    required this.x,
    required this.y,
    this.radius = 0.028,
    this.strength = 80,
  });

  HealSpot copyWith({double? x, double? y, double? radius, double? strength}) => HealSpot(
        x: x ?? this.x,
        y: y ?? this.y,
        radius: radius ?? this.radius,
        strength: strength ?? this.strength,
      );

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'radius': radius,
        'strength': strength,
      };

  static HealSpot? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final x = raw['x'];
    final y = raw['y'];
    if (x is! num || y is! num) return null;
    if (!x.isFinite || !y.isFinite) return null;
    final r = raw['radius'];
    final s = raw['strength'];
    return HealSpot(
      x: x.toDouble().clamp(0.0, 1.0).toDouble(),
      y: y.toDouble().clamp(0.0, 1.0).toDouble(),
      radius: (r is num && r.isFinite ? r.toDouble() : 0.028).clamp(0.003, 0.3).toDouble(),
      strength: (s is num && s.isFinite ? s.toDouble() : 80).clamp(0.0, 100.0).toDouble(),
    );
  }
}

/// Names of the 8 HSL mixer channels.
const List<String> hslChannelNames = [
  'Red', 'Orange', 'Yellow', 'Green', 'Aqua', 'Blue', 'Purple', 'Magenta',
];

/// Color hues (degrees) used by the HSL mixer and its UI swatches.
const List<double> hslChannelHues = [0, 30, 60, 120, 180, 220, 275, 320];

const List<Offset> identityCurvePoints = [
  Offset(0.0, 0.0),
  Offset(0.25, 0.25),
  Offset(0.5, 0.5),
  Offset(0.75, 0.75),
  Offset(1.0, 1.0),
];

const List<double> identityHsl = [
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

/// Four Lightroom-style colour-grading wheels: shadows, midtones, highlights
/// and global. Each zone stores [hue 0..360, saturation 0..100, luminance -100..100].
const List<double> identityGrading = [
  0, 0, 0,
  0, 0, 0,
  0, 0, 0,
  0, 0, 0,
];

const List<String> gradingZoneNames = ['Shadows', 'Midtones', 'Highlights', 'Global'];

/// Non-destructive tone adjustment parameters. Immutable value object.
class ToneAdjustments {
  final double exposure; // -2..2 EV
  final double contrast; // -100..100
  final double highlights; // -100..100
  final double shadows; // -100..100
  final double whites; // -100..100
  final double blacks; // -100..100
  final double temp; // -100..100 (cool -> warm)
  final double tint; // -100..100 (magenta -> green)
  final double vibrance; // -100..100
  final double saturation; // -100..100
  final double clarity; // -100..100
  final double texture; // -100..100 (fine-detail local contrast)
  final double dehaze; // -100..100
  final double sharpness; // 0..100
  final double noiseReduction; // 0..100 luminance noise reduction
  final double colorNoiseReduction; // 0..100 chroma noise reduction
  final double vignette; // -100..100 (negative brightens the corners)
  final double vignetteMidpoint; // 0..100
  final double vignetteRoundness; // -100..100
  final double vignetteFeather; // 0..100
  final double vignetteHighlights; // 0..100 (protect bright corners)
  final int vignetteStyle; // 0 highlight priority, 1 color priority, 2 paint overlay
  final double grain; // 0..100
  final bool gradingBw; // monochrome colour-grading mode (B&W + toning)
  final List<double> hsl; // 8 channels x [hue, sat, lum] in -100..100
  final List<double> grading; // 4 zones x [hue, sat, lum]
  final List<Offset> curve; // normalized tone curve control points, sorted by x
  final List<MaskLayer> masks; // Lightroom-style local masks (linear / radial / brush)
  final List<HealSpot> spots; // spot-heal dabs in the cropped output frame

  // Non-destructive geometry. Crop is normalized inside the oriented +
  // straightened canvas; quarterTurns rotates clockwise by 90° steps.
  final double cropX;
  final double cropY;
  final double cropW;
  final double cropH;
  final int quarterTurns; // 0..3 clockwise quarter turns
  final double straighten; // -45..45 degrees, positive rotates clockwise

  const ToneAdjustments({
    this.exposure = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.whites = 0,
    this.blacks = 0,
    this.temp = 0,
    this.tint = 0,
    this.vibrance = 0,
    this.saturation = 0,
    this.clarity = 0,
    this.texture = 0,
    this.dehaze = 0,
    this.sharpness = 0,
    this.noiseReduction = 0,
    this.colorNoiseReduction = 0,
    this.vignette = 0,
    this.vignetteMidpoint = 50,
    this.vignetteRoundness = 0,
    this.vignetteFeather = 50,
    this.vignetteHighlights = 0,
    this.vignetteStyle = 0,
    this.grain = 0,
    this.gradingBw = false,
    this.hsl = identityHsl,
    this.grading = identityGrading,
    this.curve = identityCurvePoints,
    this.masks = const [],
    this.spots = const [],
    this.cropX = 0,
    this.cropY = 0,
    this.cropW = 1,
    this.cropH = 1,
    this.quarterTurns = 0,
    this.straighten = 0,
  });

  static const ToneAdjustments identity = ToneAdjustments();

  ToneAdjustments copyWith({
    double? exposure,
    double? contrast,
    double? highlights,
    double? shadows,
    double? whites,
    double? blacks,
    double? temp,
    double? tint,
    double? vibrance,
    double? saturation,
    double? clarity,
    double? texture,
    double? dehaze,
    double? sharpness,
    double? noiseReduction,
    double? colorNoiseReduction,
    double? vignette,
    double? vignetteMidpoint,
    double? vignetteRoundness,
    double? vignetteFeather,
    double? vignetteHighlights,
    int? vignetteStyle,
    double? grain,
    bool? gradingBw,
    List<double>? hsl,
    List<double>? grading,
    List<Offset>? curve,
    List<MaskLayer>? masks,
    List<HealSpot>? spots,
    double? cropX,
    double? cropY,
    double? cropW,
    double? cropH,
    int? quarterTurns,
    double? straighten,
  }) {
    return ToneAdjustments(
      exposure: exposure ?? this.exposure,
      contrast: contrast ?? this.contrast,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      whites: whites ?? this.whites,
      blacks: blacks ?? this.blacks,
      temp: temp ?? this.temp,
      tint: tint ?? this.tint,
      vibrance: vibrance ?? this.vibrance,
      saturation: saturation ?? this.saturation,
      clarity: clarity ?? this.clarity,
      texture: texture ?? this.texture,
      dehaze: dehaze ?? this.dehaze,
      sharpness: sharpness ?? this.sharpness,
      noiseReduction: noiseReduction ?? this.noiseReduction,
      colorNoiseReduction: colorNoiseReduction ?? this.colorNoiseReduction,
      vignette: vignette ?? this.vignette,
      vignetteMidpoint: vignetteMidpoint ?? this.vignetteMidpoint,
      vignetteRoundness: vignetteRoundness ?? this.vignetteRoundness,
      vignetteFeather: vignetteFeather ?? this.vignetteFeather,
      vignetteHighlights: vignetteHighlights ?? this.vignetteHighlights,
      vignetteStyle: vignetteStyle ?? this.vignetteStyle,
      grain: grain ?? this.grain,
      gradingBw: gradingBw ?? this.gradingBw,
      hsl: hsl ?? this.hsl,
      grading: grading ?? this.grading,
      curve: curve ?? this.curve,
      masks: masks ?? this.masks,
      spots: spots ?? this.spots,
      cropX: cropX ?? this.cropX,
      cropY: cropY ?? this.cropY,
      cropW: cropW ?? this.cropW,
      cropH: cropH ?? this.cropH,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      straighten: straighten ?? this.straighten,
    );
  }

  /// Geometry lives with the photo, not with a reusable look: presets keep
  /// the crop and straighten that the current photo already has.
  ToneAdjustments withGeometryOf(ToneAdjustments other) => copyWith(
        cropX: other.cropX,
        cropY: other.cropY,
        cropW: other.cropW,
        cropH: other.cropH,
        quarterTurns: other.quarterTurns,
        straighten: other.straighten,
      );

  ToneAdjustments withoutGeometry() => copyWith(
        cropX: 0,
        cropY: 0,
        cropW: 1,
        cropH: 1,
        quarterTurns: 0,
        straighten: 0,
      );

  /// Linear interpolation used for preset strength (0..1).
  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static ToneAdjustments lerp(ToneAdjustments a, ToneAdjustments b, double t) {
    final c = t.clamp(0.0, 1.0);
    final newCurve = <Offset>[];
    for (var i = 0; i < b.curve.length; i++) {
      final pa = i < a.curve.length ? a.curve[i] : b.curve[i];
      final pb = b.curve[i];
      newCurve.add(Offset(_lerp(pa.dx, pb.dx, c), _lerp(pa.dy, pb.dy, c)));
    }
    final newHsl = List<double>.generate(24, (i) {
      final ha = i < a.hsl.length ? a.hsl[i] : 0.0;
      return _lerp(ha, b.hsl[i], c);
    });
    final newGrading = List<double>.generate(12, (i) {
      final ga = i < a.grading.length ? a.grading[i] : 0.0;
      return _lerp(ga, b.grading[i], c);
    });
    return ToneAdjustments(
      exposure: _lerp(a.exposure, b.exposure, c),
      contrast: _lerp(a.contrast, b.contrast, c),
      highlights: _lerp(a.highlights, b.highlights, c),
      shadows: _lerp(a.shadows, b.shadows, c),
      whites: _lerp(a.whites, b.whites, c),
      blacks: _lerp(a.blacks, b.blacks, c),
      temp: _lerp(a.temp, b.temp, c),
      tint: _lerp(a.tint, b.tint, c),
      vibrance: _lerp(a.vibrance, b.vibrance, c),
      saturation: _lerp(a.saturation, b.saturation, c),
      clarity: _lerp(a.clarity, b.clarity, c),
      texture: _lerp(a.texture, b.texture, c),
      dehaze: _lerp(a.dehaze, b.dehaze, c),
      sharpness: _lerp(a.sharpness, b.sharpness, c),
      noiseReduction: _lerp(a.noiseReduction, b.noiseReduction, c),
      colorNoiseReduction: _lerp(a.colorNoiseReduction, b.colorNoiseReduction, c),
      vignette: _lerp(a.vignette, b.vignette, c),
      vignetteMidpoint: _lerp(a.vignetteMidpoint, b.vignetteMidpoint, c),
      vignetteRoundness: _lerp(a.vignetteRoundness, b.vignetteRoundness, c),
      vignetteFeather: _lerp(a.vignetteFeather, b.vignetteFeather, c),
      vignetteHighlights: _lerp(a.vignetteHighlights, b.vignetteHighlights, c),
      vignetteStyle: c < 0.5 ? a.vignetteStyle : b.vignetteStyle,
      grain: _lerp(a.grain, b.grain, c),
      gradingBw: c < 0.5 ? a.gradingBw : b.gradingBw,
      hsl: newHsl,
      grading: newGrading,
      curve: newCurve,
      // Mask shapes are not interpolated with preset strength: a preset that
      // carries masks keeps them for every amount, otherwise the current
      // masks of [a] are preserved. Crop/straighten are always kept from [a].
      masks: b.masks.isNotEmpty ? b.masks : a.masks,
      // Heal dabs belong to the photo's content (like masks), not to a look.
      spots: a.spots,
      cropX: a.cropX,
      cropY: a.cropY,
      cropW: a.cropW,
      cropH: a.cropH,
      quarterTurns: a.quarterTurns,
      straighten: a.straighten,
    );
  }

  bool get hasHsl => hsl.any((v) => v.abs() > 0.01);

  bool get hasGrading {
    if (gradingBw) return true;
    if (grading.length < 12) return false;
    for (var z = 0; z < 4; z++) {
      final sat = grading[z * 3 + 1];
      final lum = grading[z * 3 + 2];
      if (sat.abs() > 0.01 || lum.abs() > 0.01) return true;
    }
    return false;
  }

  /// Vignette shape parameters changed away from their defaults.
  bool get hasVignetteShape =>
      vignetteMidpoint != 50 || vignetteRoundness != 0 || vignetteFeather != 50 || vignetteHighlights != 0;

  bool get hasLocalEffects => texture.abs() > 0.01 || clarity.abs() > 0.01 || dehaze.abs() > 0.01;

  /// Sharpening / noise reduction need full-pixel work beyond the colour matrix.
  bool get hasDetailEffects =>
      sharpness.abs() > 0.01 || noiseReduction.abs() > 0.01 || colorNoiseReduction.abs() > 0.01;

  /// Non-identity crop, quarter turn or straightening angle.
  bool get hasGeometry =>
      quarterTurns != 0 ||
      straighten.abs() > 0.001 ||
      (cropX - 0).abs() > 0.0005 ||
      (cropY - 0).abs() > 0.0005 ||
      (cropW - 1).abs() > 0.0005 ||
      (cropH - 1).abs() > 0.0005;

  /// At least one enabled mask actually changes pixels (has a shape and a
  /// non-identity local adjustment). Drives the CPU pipeline preview switch.
  bool get hasActiveMasks => masks.any((m) => m.isEffective);

  /// Number of masks that currently change pixels.
  int get activeMaskCount => masks.where((m) => m.isEffective).length;

  /// Spot-heal dabs need a pixel pass after the tone pipeline.
  bool get hasSpots => spots.isNotEmpty;

  /// True when a pixel-level pass (beyond the live colour matrix) is needed:
  /// tone curve, HSL mixer, colour grading, Texture/Clarity/Dehaze, the full
  /// Lightroom-style vignette or local masks.
  bool get hasPixelEffects =>
      hasCustomCurve ||
      hasHsl ||
      hasGrading ||
      hasLocalEffects ||
      hasDetailEffects ||
      hasGeometry ||
      vignette.abs() > 0.001 ||
      hasVignetteShape ||
      hasActiveMasks ||
      hasSpots;

  bool get hasCustomCurve {
    for (var i = 0; i < curve.length; i++) {
      final p = curve[i];
      if ((p.dx - p.dy).abs() > 0.012) return true;
    }
    return false;
  }

  bool get isIdentity =>
      exposure == 0 &&
      contrast == 0 &&
      highlights == 0 &&
      shadows == 0 &&
      whites == 0 &&
      blacks == 0 &&
      temp == 0 &&
      tint == 0 &&
      vibrance == 0 &&
      saturation == 0 &&
      clarity == 0 &&
      texture == 0 &&
      dehaze == 0 &&
      sharpness == 0 &&
      noiseReduction == 0 &&
      colorNoiseReduction == 0 &&
      vignette == 0 &&
      !hasVignetteShape &&
      grain == 0 &&
      !hasGeometry &&
      !hasHsl &&
      !hasGrading &&
      !hasCustomCurve &&
      masks.isEmpty &&
      spots.isEmpty;

  /// Compose two 4x5 color matrices: apply [b] first, then [a].
  static List<double> compose(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        var s = 0.0;
        for (var k = 0; k < 4; k++) {
          s += a[row * 5 + k] * b[k * 5 + col];
        }
        out[row * 5 + col] = s;
      }
      var s = a[row * 5 + 4];
      for (var k = 0; k < 4; k++) {
        s += a[row * 5 + k] * b[k * 5 + 4];
      }
      out[row * 5 + 4] = s;
    }
    return out;
  }

  static const List<double> _identityMatrix = [
    1, 0, 0, 0, 0,
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ];

  static List<double> _gainMatrix(double r, double g, double b) => [
        r, 0, 0, 0, 0,
        0, g, 0, 0, 0,
        0, 0, b, 0, 0,
        0, 0, 0, 1, 0,
      ];

  static List<double> _saturationMatrix(double s) {
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final a = 1 - s;
    return [
      lr * a + s, lg * a, lb * a, 0, 0,
      lr * a, lg * a + s, lb * a, 0, 0,
      lr * a, lg * a, lb * a + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  /// Real-time 4x5 color matrix covering exposure, white balance, contrast,
  /// highlights/shadows/whites/blacks (tonal offsets), vibrance, saturation
  /// and clarity. Curve + HSL mixer are handled by the deep pixel pipeline.
  List<double> toMatrix() {
    var m = _identityMatrix;

    final expGain = math.pow(2, exposure.clamp(-3.0, 3.0)).toDouble();
    final t = temp / 100.0;
    final ti = tint / 100.0;
    final rGain = expGain * (1 + t * 0.24) * (1 - ti * 0.05);
    final gGain = expGain * (1 + ti * 0.14);
    final bGain = expGain * (1 - t * 0.24) * (1 - ti * 0.05);
    m = compose(_gainMatrix(rGain, gGain, bGain), m);

    final s = (1 + saturation / 100.0 + vibrance / 100.0 * 0.45).clamp(0.0, 2.6).toDouble();
    m = compose(_saturationMatrix(s), m);

    final c = contrast >= 0
        ? 1 + contrast / 100.0 * 0.9
        : 1 + contrast / 100.0 * 0.7;
    final claritySlope = 1 + clarity / 100.0 * 0.14;
    final slope = c * claritySlope;
    final toneOffset =
        highlights / 100.0 * 24 + shadows / 100.0 * 26 + whites / 100.0 * 14 + blacks / 100.0 * 17;
    final offset = 128.0 * (1 - slope) + toneOffset;
    final contrastM = <double>[
      slope, 0, 0, 0, offset,
      0, slope, 0, 0, offset,
      0, 0, slope, 0, offset,
      0, 0, 0, 1, 0,
    ];
    m = compose(contrastM, m);
    return m;
  }

  ColorFilter get colorFilter => ColorFilter.matrix(toMatrix());

  Map<String, dynamic> toJson() => {
        'exposure': exposure,
        'contrast': contrast,
        'highlights': highlights,
        'shadows': shadows,
        'whites': whites,
        'blacks': blacks,
        'temp': temp,
        'tint': tint,
        'vibrance': vibrance,
        'saturation': saturation,
        'clarity': clarity,
        'texture': texture,
        'dehaze': dehaze,
        'sharpness': sharpness,
        'noiseReduction': noiseReduction,
        'colorNoiseReduction': colorNoiseReduction,
        'cropX': cropX,
        'cropY': cropY,
        'cropW': cropW,
        'cropH': cropH,
        'quarterTurns': quarterTurns,
        'straighten': straighten,
        'vignette': vignette,
        'vignetteMidpoint': vignetteMidpoint,
        'vignetteRoundness': vignetteRoundness,
        'vignetteFeather': vignetteFeather,
        'vignetteHighlights': vignetteHighlights,
        'vignetteStyle': vignetteStyle,
        'grain': grain,
        'gradingBw': gradingBw,
        'hsl': hsl,
        'grading': grading,
        'curve': curve.map((p) => [p.dx, p.dy]).toList(),
        if (masks.isNotEmpty) 'masks': masks.map((m) => m.toJson()).toList(),
        if (spots.isNotEmpty) 'spots': spots.map((s) => s.toJson()).toList(),
      };

  static double _d(dynamic v, [double fallback = 0]) {
    if (v is num) return v.toDouble();
    return fallback;
  }

  factory ToneAdjustments.fromJson(Map<String, dynamic>? json) {
    if (json == null) return identity;
    final hslRaw = json['hsl'];
    List<double> hsl = identityHsl;
    if (hslRaw is List && hslRaw.length == 24) {
      hsl = hslRaw.map((e) => _d(e)).toList();
    }
    final gradingRaw = json['grading'];
    List<double> grading = identityGrading;
    if (gradingRaw is List && gradingRaw.length == 12) {
      grading = gradingRaw.map((e) => _d(e)).toList();
    }
    List<Offset> curve = identityCurvePoints;
    final curveRaw = json['curve'];
    if (curveRaw is List && curveRaw.length >= 2) {
      final pts = <Offset>[];
      for (final p in curveRaw) {
        if (p is List && p.length == 2) {
          pts.add(Offset(_d(p[0]).clamp(0.0, 1.0), _d(p[1]).clamp(0.0, 1.0)));
        }
      }
      if (pts.length >= 2) {
        pts.sort((a, b) => a.dx.compareTo(b.dx));
        curve = pts;
      }
    }
    final masks = <MaskLayer>[];
    final masksRaw = json['masks'];
    if (masksRaw is List) {
      for (final raw in masksRaw) {
        final m = MaskLayer.fromJson(raw);
        if (m != null) masks.add(m);
      }
      if (masks.length > 16) masks.removeRange(16, masks.length);
    }
    final spots = <HealSpot>[];
    final spotsRaw = json['spots'];
    if (spotsRaw is List) {
      for (final raw in spotsRaw) {
        final s = HealSpot.fromJson(raw);
        if (s != null) spots.add(s);
      }
      if (spots.length > 80) spots.removeRange(0, spots.length - 80);
    }
    final rawTurns = (json['quarterTurns'] as num?)?.toInt() ?? 0;
    final quarterTurns = ((rawTurns % 4) + 4) % 4;
    final cropW = _d(json['cropW'], 1).clamp(0.04, 1.0).toDouble();
    final cropH = _d(json['cropH'], 1).clamp(0.04, 1.0).toDouble();
    final cropX = _d(json['cropX']).clamp(0.0, 1.0 - cropW).toDouble();
    final cropY = _d(json['cropY']).clamp(0.0, 1.0 - cropH).toDouble();
    return ToneAdjustments(
      exposure: _d(json['exposure']),
      contrast: _d(json['contrast']),
      highlights: _d(json['highlights']),
      shadows: _d(json['shadows']),
      whites: _d(json['whites']),
      blacks: _d(json['blacks']),
      temp: _d(json['temp']),
      tint: _d(json['tint']),
      vibrance: _d(json['vibrance']),
      saturation: _d(json['saturation']),
      clarity: _d(json['clarity']),
      texture: _d(json['texture']),
      dehaze: _d(json['dehaze']),
      sharpness: _d(json['sharpness']),
      noiseReduction: _d(json['noiseReduction']).clamp(0.0, 100.0).toDouble(),
      colorNoiseReduction: _d(json['colorNoiseReduction']).clamp(0.0, 100.0).toDouble(),
      vignette: _d(json['vignette']),
      vignetteMidpoint: _d(json['vignetteMidpoint'], 50),
      vignetteRoundness: _d(json['vignetteRoundness']),
      vignetteFeather: _d(json['vignetteFeather'], 50),
      vignetteHighlights: _d(json['vignetteHighlights']),
      vignetteStyle: ((json['vignetteStyle'] as num?)?.toInt() ?? 0).clamp(0, 2),
      grain: _d(json['grain']),
      gradingBw: json['gradingBw'] == true,
      hsl: hsl,
      grading: grading,
      curve: curve,
      masks: masks,
      spots: spots,
      cropX: cropX,
      cropY: cropY,
      cropW: cropW,
      cropH: cropH,
      quarterTurns: quarterTurns,
      straighten: _d(json['straighten']).clamp(-45.0, 45.0).toDouble(),
    );
  }
}

/// Pixel size after quarter-turn rotation. Swap width and height for 90°/270°.
Size orientedPhotoSize(Size source, int quarterTurns) {
  final t = ((quarterTurns % 4) + 4) % 4;
  if (t.isOdd) return Size(source.height, source.width);
  return source;
}

/// Pixel size of the cropped output for a source of [source] pixels. With
/// [ignoreCrop] the full oriented (and straightened) frame is returned, which
/// is what the interactive crop editor shows.
Size adjustedPhotoSize(Size source, ToneAdjustments adj, {bool ignoreCrop = false}) {
  final oriented = orientedPhotoSize(source, adj.quarterTurns);
  if (ignoreCrop) return oriented;
  return Size(
    math.max(1, (oriented.width * adj.cropW).round()).toDouble(),
    math.max(1, (oriented.height * adj.cropH).round()).toDouble(),
  );
}

/// Evaluate the tone curve (normalized y for normalized x) with smooth
/// interpolation between control points.
double evaluateCurve(List<Offset> pts, double x) {
  if (pts.isEmpty) return x;
  final c = x.clamp(0.0, 1.0);
  if (c <= pts.first.dx) return pts.first.dy + (c - 0) * (pts.first.dy - pts.first.dx);
  if (c >= pts.last.dx) return pts.last.dy + (c - 1) * (pts.last.dy - pts.last.dx);
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i], b = pts[i + 1];
    if (c >= a.dx && c <= b.dx) {
      final span = b.dx - a.dx;
      if (span <= 1e-6) return b.dy;
      final t = (c - a.dx) / span;
      final s = t * t * (3 - 2 * t);
      return a.dy + (b.dy - a.dy) * s;
    }
  }
  return c;
}
