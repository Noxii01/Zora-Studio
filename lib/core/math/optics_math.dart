// Pure Dart optics & exposure math. 100% offline.
import 'dart:math' as math;

class SensorFormat {
  final String name;
  final double widthMm;
  final double heightMm;
  final double crop;
  final double cocMm; // circle of confusion for critical sharpness
  const SensorFormat(this.name, this.widthMm, this.heightMm, this.crop, this.cocMm);
  double get areaMm2 => widthMm * heightMm;
  double get diagonalMm => math.sqrt(widthMm * widthMm + heightMm * heightMm);
}

const List<SensorFormat> sensorFormats = [
  SensorFormat('Full Frame', 36.0, 24.0, 1.0, 0.030),
  SensorFormat('APS-C (1.5x)', 23.5, 15.6, 1.5, 0.020),
  SensorFormat('Canon APS-C (1.6x)', 22.3, 14.9, 1.6, 0.019),
  SensorFormat('Micro Four Thirds', 17.3, 13.0, 2.0, 0.015),
  SensorFormat('APS-C Canon / 1-inch+', 13.2, 8.8, 2.7, 0.011),
  SensorFormat('Medium Format', 43.8, 32.9, 0.79, 0.037),
];

// ---------------------------------------------------------------------------
// Field of view
// ---------------------------------------------------------------------------
class FovResult {
  final double horizontalDeg, verticalDeg, diagonalDeg;
  const FovResult(this.horizontalDeg, this.verticalDeg, this.diagonalDeg);
  double sceneWidthM(double distanceM) =>
      2 * distanceM * math.tan(horizontalDeg * math.pi / 360.0);
  double sceneHeightM(double distanceM) =>
      2 * distanceM * math.tan(verticalDeg * math.pi / 360.0);
}

FovResult computeFov(double focalMm, SensorFormat sensor, {bool portrait = false}) {
  final w = portrait ? sensor.heightMm : sensor.widthMm;
  final h = portrait ? sensor.widthMm : sensor.heightMm;
  final f = focalMm <= 0 ? 1.0 : focalMm;
  double ang(double dim) => 2 * math.atan(dim / (2 * f)) * 180 / math.pi;
  return FovResult(ang(w), ang(h), ang(sensor.diagonalMm));
}

// ---------------------------------------------------------------------------
// Depth of field
// ---------------------------------------------------------------------------
class DofResult {
  final double focusM;
  final double nearM;
  final double farM;
  final bool farInfinite;
  final double totalM; // capped for infinite
  final double inFrontPct, behindPct;
  final double hyperfocalM;
  final double magnification;
  const DofResult({
    required this.focusM,
    required this.nearM,
    required this.farM,
    required this.farInfinite,
    required this.totalM,
    required this.inFrontPct,
    required this.behindPct,
    required this.hyperfocalM,
    required this.magnification,
  });
}

double hyperfocalMeters(double focalMm, double aperture, double cocMm) {
  final h = (focalMm * focalMm) / (aperture * cocMm) + focalMm;
  return h / 1000.0;
}

DofResult computeDof(double focalMm, double aperture, double focusM, double cocMm) {
  final f = focalMm;
  final n = aperture;
  final c = cocMm;
  final hMm = (f * f) / (n * c) + f;
  final sMm = focusM * 1000.0;
  final nearMm = sMm * (hMm - f) / (hMm + sMm - 2 * f);
  final denom = hMm - sMm;
  double farMm;
  bool inf = false;
  if (denom <= 0.0001) {
    inf = true;
    farMm = double.infinity;
  } else {
    farMm = sMm * (hMm - f) / denom;
  }
  final nearM = nearMm / 1000.0;
  final farMVal = inf ? double.infinity : farMm / 1000.0;
  final focus = focusM;
  final inFront = focus - nearM;
  double total;
  double inPct;
  double behindPct;
  if (inf) {
    total = double.infinity;
    // percentages are computed on a nominal far bound for display
    final nominalFar = math.max(100.0, focus * 4);
    final tot = nominalFar - nearM;
    inPct = (inFront / tot * 100).clamp(0, 100).toDouble();
    behindPct = 100 - inPct;
  } else {
    total = farMVal - nearM;
    inPct = total <= 0 ? 0 : (inFront / total * 100).clamp(0, 100).toDouble();
    behindPct = 100 - inPct;
  }
  return DofResult(
    focusM: focus,
    nearM: nearM,
    farM: farMVal,
    farInfinite: inf,
    totalM: total,
    inFrontPct: inPct,
    behindPct: behindPct,
    hyperfocalM: hMm / 1000.0,
    magnification: f / (sMm - f),
  );
}

// ---------------------------------------------------------------------------
// Spot stars (NPF / 500 / 300 / 250 rules)
// ---------------------------------------------------------------------------
double pixelPitchUm(SensorFormat sensor, double megapixels) {
  if (megapixels <= 0) return 4.0;
  // square pixel approximation from sensor area
  return math.sqrt(sensor.areaMm2 * 1e6 / megapixels);
}

class SpotStarsResult {
  final double npfAccurateSec, npfRelaxedSec, rule500Sec, rule300Sec, rule250Sec;
  final double pixelPitchUm, equivFocalMm;
  const SpotStarsResult({
    required this.npfAccurateSec,
    required this.npfRelaxedSec,
    required this.rule500Sec,
    required this.rule300Sec,
    required this.rule250Sec,
    required this.pixelPitchUm,
    required this.equivFocalMm,
  });
}

SpotStarsResult computeSpotStars({
  required double focalMm,
  required double aperture,
  required SensorFormat sensor,
  required double megapixels,
  double declinationDeg = 0,
}) {
  final p = pixelPitchUm(sensor, megapixels);
  final f = focalMm;
  final n = aperture;
  // NPF accurate (Lonely Speck): (35 * N + 30 * p) / f
  final npf = (35.0 * n + 30.0 * p) / f;
  final cosDec = declinationDeg.abs() > 80 ? 0.15 : math.cos(declinationDeg * math.pi / 180.0);
  final relaxed = npf * 1.6 / cosDec;
  final eq = f * sensor.crop;
  return SpotStarsResult(
    npfAccurateSec: npf,
    npfRelaxedSec: npf < 30 ? relaxed.clamp(npf, 30.0) : relaxed,
    rule500Sec: 500.0 / eq,
    rule300Sec: 300.0 / eq,
    rule250Sec: 250.0 / eq,
    pixelPitchUm: p,
    equivFocalMm: eq,
  );
}

// ---------------------------------------------------------------------------
// Star trails
// ---------------------------------------------------------------------------
const double siderealRateDegPerHour = 360.0 / 23.9344696; // 15.041 deg / hour

class StarTrailsResult {
  final int frames;
  final double totalMinutes;
  final double trailDegrees;
  final double perFrameDeg;
  const StarTrailsResult({
    required this.frames,
    required this.totalMinutes,
    required this.trailDegrees,
    required this.perFrameDeg,
  });
}

StarTrailsResult computeStarTrails({
  required double exposureSec,
  required double gapSec,
  double totalMinutes = 0,
  double targetAngleDeg = 0,
  double declinationDeg = 0,
}) {
  final cosDec = declinationDeg.abs() > 80 ? 0.15 : math.cos(declinationDeg * math.pi / 180.0);
  final rate = siderealRateDegPerHour * cosDec; // deg per hour for this star
  final interval = exposureSec + gapSec;
  double minutes;
  if (totalMinutes > 0) {
    minutes = totalMinutes;
  } else {
    minutes = targetAngleDeg / rate * 60.0;
  }
  final frames = interval <= 0 ? 0 : (minutes * 60.0 / interval).floor();
  // integrated (open-shutter) arc length
  final trailDeg = (frames * exposureSec) / 3600.0 * rate;
  final perFrameDeg = exposureSec / 3600.0 * rate;
  return StarTrailsResult(
    frames: frames,
    totalMinutes: minutes,
    trailDegrees: trailDeg,
    perFrameDeg: perFrameDeg,
  );
}

// ---------------------------------------------------------------------------
// Timelapse solver
// ---------------------------------------------------------------------------
class TimelapseSolution {
  final double? intervalSec, clipSeconds, shootingSeconds;
  final int? shots;
  final double storageGb;
  const TimelapseSolution(
      {this.intervalSec, this.clipSeconds, this.shootingSeconds, this.shots, required this.storageGb});
}

/// Solves interval, clip length, shooting duration and shot count.
/// Any two of the four values must be provided. clip = shots / fps;
/// shooting = shots * interval.
TimelapseSolution solveTimelapse({
  double? intervalSec,
  double? clipSeconds,
  double? shootingSeconds,
  int? shots,
  required double fps,
  double photoMb = 30,
}) {
  double? i = intervalSec, c = clipSeconds, s = shootingSeconds;
  int? n = shots;
  int given = [i != null, c != null, s != null, n != null].where((e) => e).length;
  if (given < 2) {
    // derive what we can, leave the rest null
  }
  // Iterate a few times: all relations are simple proportionalities.
  for (var k = 0; k < 4; k++) {
    if (n != null && c == null) c = n / fps;
    if (c != null && n == null) n = (c * fps).round();
    if (i != null && n != null && s == null) s = i * n;
    if (i != null && s != null && n == null) n = (s / i).round();
    if (s != null && n != null && i == null && n > 0) i = s / n;
    if (s != null && c != null && i == null && c > 0) {
      n ??= (c * fps).round();
      i = s / n;
    }
    if (s == null && i != null && c != null) {
      n ??= (c * fps).round();
      s = i * n;
    }
    if (c == null && s != null && i != null) {
      n ??= (s / i).round();
      c = n / fps;
    }
  }
  final storage = n != null ? n * photoMb / 1024.0 : 0.0;
  return TimelapseSolution(
      intervalSec: i, clipSeconds: c, shootingSeconds: s, shots: n, storageGb: storage);
}

// ---------------------------------------------------------------------------
// Exposure / ND
// ---------------------------------------------------------------------------
double computeEv100(double shutterSec, double aperture, double iso) {
  return (math.log(aperture * aperture / shutterSec) / math.ln2) -
      (math.log(iso / 100.0) / math.ln2);
}

double shutterFromEv(double ev100, double aperture, double iso) {
  final evAtIso = ev100 + math.log(iso / 100.0) / math.ln2;
  return aperture * aperture / math.pow(2, evAtIso);
}

double apertureFromEv(double ev100, double shutterSec, double iso) {
  final evAtIso = ev100 + math.log(iso / 100.0) / math.ln2;
  return math.sqrt(math.pow(2, evAtIso) * shutterSec).toDouble();
}

double isoFromEv(double ev100, double shutterSec, double aperture) {
  final evAtIso = math.log(aperture * aperture / shutterSec) / math.ln2;
  return 100.0 * math.pow(2, evAtIso - ev100);
}

double ndStopsFactor(double stops) => math.pow(2, stops).toDouble();

String formatShutter(double sec) {
  if (sec >= 3600) return '${(sec / 3600).toStringAsFixed(1)} h';
  if (sec >= 60) {
    final m = sec ~/ 60;
    final s = (sec - m * 60).round();
    return s == 0 ? '${m}m' : '${m}m ${s}s';
  }
  if (sec >= 1) return '${sec.toStringAsFixed(sec >= 10 ? 0 : 1)}s';
  final denom = 1 / sec;
  // snap to common fractions
  const common = [8000, 6400, 5000, 4000, 3200, 2500, 2000, 1600, 1250, 1000, 800, 640, 500, 400, 320, 250, 200, 160, 125, 100, 80, 60, 50, 40, 30, 25, 20, 15, 13, 10, 8, 6, 5, 4, 3, 2.5];
  for (final c in common) {
    if ((denom - c).abs() / c < 0.03) {
      return '1/${c == c.roundToDouble() ? c.round() : c}s';
    }
  }
  return '1/${denom.round()}s';
}

String formatAperture(double n) {
  if ((n - n.roundToDouble()).abs() < 0.05) return 'f/${n.round()}';
  return 'f/${n.toStringAsFixed(1)}';
}

String formatIso(double iso) => 'ISO ${iso.round()}';

const List<double> commonShutterSeconds = [
  1 / 8000, 1 / 4000, 1 / 2000, 1 / 1000, 1 / 500, 1 / 250, 1 / 125, 1 / 60, 1 / 30, 1 / 15,
  1 / 8, 1 / 4, 1 / 2, 1, 2, 4, 8, 15, 30, 60, 120, 240, 480, 900,
];

const List<double> commonApertures = [
  1.2, 1.4, 1.8, 2.0, 2.8, 3.2, 4.0, 5.6, 6.3, 8.0, 9.0, 11.0, 13.0, 16.0, 18.0, 20.0, 22.0,
];

const List<double> commonIsos = [
  50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500,
  3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 25600, 51200, 102400,
];

const List<double> standardFocusDistances = [
  0.5, 0.75, 1, 1.5, 2, 3, 5, 7, 10, 15, 20, 30, 50, 100,
];

const List<double> hyperfocalFocals = [
  14, 16, 18, 20, 24, 28, 35, 40, 50, 70, 85, 105, 135, 200,
];

const List<double> hyperfocalApertures = [1.4, 2, 2.8, 4, 5.6, 8, 11, 16, 22];

// ---------------------------------------------------------------------------
// Focal length match
// ---------------------------------------------------------------------------
class FocalMatchResult {
  final double equivFocalMm; // full-frame equivalent of source lens
  final double targetFocalMm; // focal length on target body giving the same framing
  final double equivAperture; // full-frame equivalent aperture for depth of field
  final double targetApertureForSameDof;
  const FocalMatchResult(this.equivFocalMm, this.targetFocalMm, this.equivAperture,
      this.targetApertureForSameDof);
}

FocalMatchResult matchFocalLengths(
    double focalMm, double aperture, SensorFormat from, SensorFormat to) {
  final equivF = focalMm * from.crop;
  final targetF = equivF / to.crop;
  final equivA = aperture * from.crop;
  final targetA = equivA / to.crop;
  return FocalMatchResult(equivF, targetF, equivA, targetA);
}

// ---------------------------------------------------------------------------
// Subject distance
// ---------------------------------------------------------------------------
class SubjectDistanceResult {
  final double byHeightM, byWidthM;
  const SubjectDistanceResult(this.byHeightM, this.byWidthM);
}

SubjectDistanceResult subjectDistance({
  required double realHeightM,
  required double realWidthM,
  required double focalMm,
  required SensorFormat sensor,
  bool portrait = false,
}) {
  final sw = portrait ? sensor.heightMm : sensor.widthMm;
  final sh = portrait ? sensor.widthMm : sensor.heightMm;
  final byHeight = (realHeightM * focalMm * 1000.0) / sh / 1000.0;
  final byWidth = (realWidthM * focalMm * 1000.0) / sw / 1000.0;
  return SubjectDistanceResult(byHeight, byWidth);
}

double mToFeet(double m) => m * 3.28084;
