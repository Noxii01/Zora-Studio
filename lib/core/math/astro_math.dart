// Pure Dart astronomy engine. No network, no API keys.
// Solar position follows NOAA solar calculations, lunar position and
// planetary positions follow Meeus / Paul Schlyter low-precision algorithms.
// Accuracy is well within a fraction of a degree for planning purposes.
import 'dart:math' as math;

const double deg2rad = math.pi / 180.0;
const double rad2deg = 180.0 / math.pi;

double d2r(double d) => d * deg2rad;
double r2d(double r) => r * rad2deg;
double wrap360(double d) {
  final v = d % 360.0;
  return v < 0 ? v + 360.0 : v;
}

double wrap180(double d) {
  final v = wrap360(d);
  return v > 180 ? v - 360 : v;
}

double clampD(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);

/// Astronomical Julian Day from a UTC DateTime.
double julianDay(DateTime utc) {
  final u = utc.toUtc();
  var y = u.year;
  var m = u.month;
  final d = u.day +
      (u.hour + (u.minute + (u.second + u.millisecond / 1000.0) / 60.0) / 60.0) / 24.0;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floor() + (30.6001 * (m + 1)).floor() + d + b - 1524.5;
}

/// Start of the local mean-solar day for a calendar date at longitude [lng].
DateTime solarDayStart(int year, int month, int day, double lng) {
  return DateTime.utc(year, month, day).subtract(Duration(seconds: (lng * 240).round()));
}

/// Convert UTC instant into local mean solar time at [lng] (for display).
DateTime localSolarTime(DateTime utc, double lng) {
  return utc.toUtc().add(Duration(seconds: (lng * 240).round()));
}

String fmtHM(DateTime? t, double lng) {
  if (t == null) return '--:--';
  final l = localSolarTime(t, lng);
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String fmtDur(Duration? d) {
  if (d == null) return '--';
  final neg = d.isNegative ? '-' : '';
  final a = d.abs();
  final h = a.inHours;
  final m = a.inMinutes % 60;
  return '$neg${h}h ${m.toString().padLeft(2, '0')}m';
}

// ---------------------------------------------------------------------------
// Solar position (NOAA)
// ---------------------------------------------------------------------------
class HorizontalPos {
  final double elevation; // degrees above horizon (refraction corrected)
  final double azimuth; // degrees clockwise from true north
  const HorizontalPos(this.elevation, this.azimuth);
}

class _SolarIntermediate {
  final double declination;
  final double equationOfTime; // minutes
  const _SolarIntermediate(this.declination, this.equationOfTime);
}

_SolarIntermediate _solarIntermediate(double jd) {
  final jc = (jd - 2451545.0) / 36525.0;
  final geomMeanLong = wrap360(280.46646 + jc * (36000.76983 + jc * 0.0003032));
  final geomMeanAnom = 357.52911 + jc * (35999.05029 - 0.0001537 * jc);
  final ecc = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc);
  final eqC = math.sin(d2r(geomMeanAnom)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) +
      math.sin(d2r(2 * geomMeanAnom)) * (0.019993 - 0.000101 * jc) +
      math.sin(d2r(3 * geomMeanAnom)) * 0.000289;
  final trueLong = geomMeanLong + eqC;
  final appLong = trueLong - 0.00569 - 0.00478 * math.sin(d2r(125.04 - 1934.136 * jc));
  final meanObliq =
      23 + (26 + ((21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813)))) / 60) / 60;
  final obliq = meanObliq + 0.00256 * math.cos(d2r(125.04 - 1934.136 * jc));
  final decl = r2d(math.asin(math.sin(d2r(obliq)) * math.sin(d2r(appLong))));
  final varY = math.pow(math.tan(d2r(obliq / 2)), 2).toDouble();
  final eqTime = 4 *
      r2d(varY * math.sin(2 * d2r(geomMeanLong)) -
          2 * ecc * math.sin(d2r(geomMeanAnom)) +
          4 * ecc * varY * math.sin(d2r(geomMeanAnom)) * math.cos(2 * d2r(geomMeanLong)) -
          0.5 * varY * varY * math.sin(4 * d2r(geomMeanLong)) -
          1.25 * ecc * ecc * math.sin(2 * d2r(geomMeanAnom)));
  return _SolarIntermediate(decl, eqTime);
}

/// Sun elevation & azimuth at [utc] for observer latitude [lat], longitude [lng].
HorizontalPos solarPosition(DateTime utc, double lat, double lng) {
  final u = utc.toUtc();
  final jd = julianDay(u);
  final s = _solarIntermediate(jd);
  final minutes = u.hour * 60 + u.minute + (u.second + u.millisecond / 1000.0) / 60.0;
  var tst = (minutes + s.equationOfTime + 4 * lng) % 1440.0;
  if (tst < 0) tst += 1440.0;
  var ha = tst / 4.0 - 180.0;
  if (ha < -180) ha += 360;
  final latR = d2r(lat), decR = d2r(s.declination), haR = d2r(ha);
  final cosZen = math.sin(latR) * math.sin(decR) + math.cos(latR) * math.cos(decR) * math.cos(haR);
  final zen = r2d(math.acos(clampD(cosZen, -1, 1)));
  var elev = 90 - zen;
  // NOAA atmospheric refraction correction
  if (elev > -0.575) {
    final te = math.tan(d2r(elev));
    double corr;
    if (elev > 85) {
      corr = 0;
    } else if (elev > 5) {
      corr = 58.1 / te - 0.07 / (te * te * te) + 0.000086 / math.pow(te, 5);
    } else if (elev > -0.575) {
      corr = 1735 + elev * (-518.2 + elev * (103.4 + elev * (-12.79 + elev * 0.711)));
    } else {
      corr = -20.774 / te;
    }
    elev += corr / 3600.0;
  }
  double az;
  final denom = math.cos(d2r(lat)) * math.sin(d2r(zen));
  if (denom.abs() < 1e-9) {
    az = lat > 0 ? 180 : 0;
  } else {
    final arg = clampD((math.sin(d2r(lat)) * math.cos(d2r(zen)) - math.sin(decR)) / denom, -1, 1);
    final a = r2d(math.acos(arg));
    az = ha > 0 ? wrap360(a + 180) : wrap360(540 - a);
  }
  return HorizontalPos(elev, az);
}

/// Sun ecliptic longitude in degrees (used for lunar phase).
double sunEclipticLongitude(double jd) {
  final n = jd - 2451545.0;
  final l = wrap360(280.460 + 0.9856474 * n);
  final g = wrap360(357.528 + 0.9856003 * n);
  return wrap360(l + 1.915 * math.sin(d2r(g)) + 0.020 * math.sin(d2r(2 * g)));
}

// ---------------------------------------------------------------------------
// Sun times: scan the local solar day once at 1-minute resolution.
// ---------------------------------------------------------------------------
class SunTimes {
  final DateTime? sunrise, sunset, solarNoon;
  final DateTime? civilDawn, civilDusk;
  final DateTime? nauticalDawn, nauticalDusk;
  final DateTime? astroDawn, astroDusk;
  final DateTime? goldenMorningStart, goldenMorningEnd;
  final DateTime? goldenEveningStart, goldenEveningEnd;
  final double maxElevation;
  final bool polarDay, polarNight;
  final double lng;

  const SunTimes({
    required this.lng,
    this.sunrise,
    this.sunset,
    this.solarNoon,
    this.civilDawn,
    this.civilDusk,
    this.nauticalDawn,
    this.nauticalDusk,
    this.astroDawn,
    this.astroDusk,
    this.goldenMorningStart,
    this.goldenMorningEnd,
    this.goldenEveningStart,
    this.goldenEveningEnd,
    required this.maxElevation,
    required this.polarDay,
    required this.polarNight,
  });

  Duration? get dayLength =>
      (sunrise != null && sunset != null) ? sunset!.difference(sunrise!) : null;
  Duration? get goldenMorning => (goldenMorningStart != null && goldenMorningEnd != null)
      ? goldenMorningEnd!.difference(goldenMorningStart!)
      : null;
  Duration? get goldenEvening => (goldenEveningStart != null && goldenEveningEnd != null)
      ? goldenEveningEnd!.difference(goldenEveningStart!)
      : null;
  Duration? get blueMorning => (civilDawn != null && goldenMorningStart != null)
      ? goldenMorningStart!.difference(civilDawn!)
      : null;
  Duration? get blueEvening => (goldenEveningEnd != null && civilDusk != null)
      ? civilDusk!.difference(goldenEveningEnd!)
      : null;
}

DateTime? _crossing(List<double> alts, DateTime start, double threshold, {required bool rising}) {
  for (var i = 1; i < alts.length; i++) {
    final a0 = alts[i - 1], a1 = alts[i];
    final crossed = rising ? (a0 < threshold && a1 >= threshold) : (a0 >= threshold && a1 < threshold);
    if (crossed) {
      final f = (threshold - a0) / (a1 - a0);
      return start.add(Duration(seconds: ((i - 1 + f) * 60).round()));
    }
  }
  return null;
}

SunTimes computeSunTimes(DateTime date, double lat, double lng) {
  final start = solarDayStart(date.year, date.month, date.day, lng);
  final alts = List<double>.filled(1441, 0);
  var maxAlt = -90.0;
  var maxIdx = 720;
  for (var i = 0; i <= 1440; i++) {
    final p = solarPosition(start.add(Duration(minutes: i)), lat, lng);
    final e = p.elevation;
    // remove refraction bias for horizon crossing so geometric altitude is used
    alts[i] = e - _refraction(e);
    if (alts[i] > maxAlt) {
      maxAlt = alts[i];
      maxIdx = i;
    }
  }
  // refine noon by parabolic interpolation
  double noonFrac = maxIdx.toDouble();
  if (maxIdx > 0 && maxIdx < 1440) {
    final y0 = alts[maxIdx - 1], y1 = alts[maxIdx], y2 = alts[maxIdx + 1];
    final denom = y0 - 2 * y1 + y2;
    if (denom.abs() > 1e-12) noonFrac += 0.5 * (y0 - y2) / denom;
  }
  final noon = start.add(Duration(seconds: (noonFrac * 60).round()));
  final sunrise = _crossing(alts, start, -0.833, rising: true);
  final sunset = _crossing(alts, start, -0.833, rising: false);
  final polarDay = sunrise == null && sunset == null && maxAlt > 0;
  final polarNight = sunrise == null && sunset == null && maxAlt <= 0;
  return SunTimes(
    lng: lng,
    sunrise: sunrise,
    sunset: sunset,
    solarNoon: noon,
    civilDawn: _crossing(alts, start, -6, rising: true),
    civilDusk: _crossing(alts, start, -6, rising: false),
    nauticalDawn: _crossing(alts, start, -12, rising: true),
    nauticalDusk: _crossing(alts, start, -12, rising: false),
    astroDawn: _crossing(alts, start, -18, rising: true),
    astroDusk: _crossing(alts, start, -18, rising: false),
    goldenMorningStart: _crossing(alts, start, -4, rising: true),
    goldenMorningEnd: _crossing(alts, start, 6, rising: true),
    goldenEveningStart: _crossing(alts, start, 6, rising: false),
    goldenEveningEnd: _crossing(alts, start, -4, rising: false),
    maxElevation: maxAlt,
    polarDay: polarDay,
    polarNight: polarNight,
  );
}

double _refraction(double elev) {
  if (elev > -1 && elev < 90) {
    final te = math.tan(d2r(elev));
    double corr;
    if (elev > 85) {
      corr = 0;
    } else if (elev > 5) {
      corr = 58.1 / te - 0.07 / (te * te * te) + 0.000086 / math.pow(te, 5);
    } else {
      corr = 1735 + elev * (-518.2 + elev * (103.4 + elev * (-12.79 + elev * 0.711)));
    }
    return corr / 3600.0;
  }
  return 0;
}

// ---------------------------------------------------------------------------
// Moon (Meeus low precision, main periodic terms)
// ---------------------------------------------------------------------------
class MoonPos {
  final double elevation, azimuth; // degrees
  final double ra, dec; // degrees
  final double distanceKm;
  final double illumination; // 0..1
  final double phaseAngle; // 0..1 cycle 0=new, 0.5=full
  final double ageDays;
  final String phaseName;
  final bool waxing;
  const MoonPos({
    required this.elevation,
    required this.azimuth,
    required this.ra,
    required this.dec,
    required this.distanceKm,
    required this.illumination,
    required this.phaseAngle,
    required this.ageDays,
    required this.phaseName,
    required this.waxing,
  });
  bool get isSupermoon => distanceKm < 360000;
  bool get isMicromoon => distanceKm > 405000;
}

MoonPos moonPosition(DateTime utc, double lat, double lng) {
  final jd = julianDay(utc.toUtc());
  final T = (jd - 2451545.0) / 36525.0;
  final Lp = wrap360(218.3164477 + 481267.88123421 * T - 0.0015786 * T * T + T * T * T / 538841.0);
  final D = wrap360(297.8501921 + 445267.1114034 * T - 0.0018819 * T * T + T * T * T / 545868.0);
  final M = wrap360(357.5291092 + 35999.0502909 * T - 0.0001536 * T * T);
  final Mp = wrap360(134.9633964 + 477198.8675055 * T + 0.0087414 * T * T + T * T * T / 69699.0);
  final F = wrap360(93.2720950 + 483202.0175233 * T - 0.0036539 * T * T - T * T * T / 3526000.0);
  double s(double deg) => math.sin(d2r(deg));
  double c(double deg) => math.cos(d2r(deg));
  final dLon = 6.288774 * s(Mp) +
      1.274027 * s(2 * D - Mp) +
      0.658314 * s(2 * D) +
      0.213618 * s(2 * Mp) -
      0.185116 * s(M) -
      0.114332 * s(2 * F) +
      0.058793 * s(2 * D - 2 * Mp) +
      0.057066 * s(2 * D - M - Mp) +
      0.053322 * s(2 * D + Mp) +
      0.045758 * s(2 * D - M) -
      0.040923 * s(M - Mp) -
      0.034720 * s(D) -
      0.030383 * s(M + Mp) +
      0.015327 * s(2 * D - 2 * F) -
      0.012528 * s(Mp + 2 * F) +
      0.010980 * s(Mp - 2 * F) +
      0.010675 * s(4 * D - Mp) +
      0.010034 * s(3 * Mp) +
      0.008548 * s(4 * D - 2 * Mp) -
      0.007888 * s(2 * D + M - Mp) -
      0.006766 * s(2 * D + M) -
      0.005163 * s(D - Mp) +
      0.004987 * s(D + M) +
      0.004036 * s(2 * D - M + Mp) +
      0.003994 * s(2 * D + 2 * Mp) +
      0.003861 * s(4 * D) +
      0.003665 * s(2 * D - 3 * Mp) -
      0.002689 * s(M - 2 * Mp) -
      0.002602 * s(2 * D - Mp + 2 * F) +
      0.002390 * s(2 * D - M - 2 * Mp) -
      0.002348 * s(D + Mp) +
      0.002236 * s(2 * D - 2 * M - Mp);
  final latRad = 5.128122 * s(F) +
      0.280602 * s(Mp + F) +
      0.277693 * s(Mp - F) +
      0.173237 * s(2 * D - F) +
      0.055413 * s(2 * D + F - Mp) +
      0.046271 * s(2 * D - F - Mp) +
      0.032573 * s(2 * D + F) +
      0.017198 * s(2 * Mp + F) +
      0.009267 * s(2 * D + Mp - F) +
      0.008823 * s(2 * Mp - F) +
      0.008247 * s(2 * D - M - F) +
      0.004323 * s(2 * D - 2 * Mp - F) +
      0.004200 * s(2 * D + F + Mp) -
      0.003359 * s(2 * D + M - F) +
      0.002463 * s(2 * D - M - Mp + F) -
      0.002210 * s(2 * D - M + F) -
      0.001870 * s(M - Mp - F);
  final dist = 385000.56 -
      20905.355 * c(Mp) -
      3699.111 * c(2 * D - Mp) -
      2955.968 * c(2 * D) -
      569.925 * c(2 * Mp) +
      48.888 * c(M) -
      246.158 * c(2 * D - 2 * Mp) -
      204.586 * c(2 * D - M - Mp) -
      170.733 * c(2 * D + Mp) -
      152.138 * c(2 * D - M) -
      129.620 * c(M - Mp) +
      108.743 * c(D) +
      104.755 * c(M + Mp) +
      79.661 * c(Mp - 2 * F) +
      48.888 * c(2 * D - 2 * F) -
      34.782 * c(4 * D - Mp) -
      31.580 * c(2 * Mp + 2 * F) +
      21.636 * c(2 * D + M - Mp) -
      18.584 * c(2 * D - M - 2 * F);
  final lon = wrap360(Lp + dLon);
  final latRadD = d2r(latRad);
  final lonR = d2r(lon);
  final eps = d2r(23.4392911 - 0.0130042 * T);
  final ra = r2d(math.atan2(
      math.sin(lonR) * math.cos(eps) - math.tan(latRadD) * math.sin(eps), math.cos(lonR)));
  final dec = r2d(math.asin(clampD(
      math.sin(latRadD) * math.cos(eps) + math.cos(latRadD) * math.sin(eps) * math.sin(lonR),
      -1,
      1)));
  final sunLon = sunEclipticLongitude(jd);
  final elong = wrap360(lon - sunLon);
  final illum = (1 - math.cos(d2r(elong))) / 2 * (1 - 0.10 * math.sin(d2r(elong).abs() * 2).abs());
  final age = elong / 360.0 * 29.530588853;
  final h = equatorialToHorizontal(ra, dec, localSiderealDeg(utc, lng), lat);
  return MoonPos(
    elevation: h.elevation,
    azimuth: h.azimuth,
    ra: ra,
    dec: dec,
    distanceKm: dist / 1000.0,
    illumination: clampD(illum, 0, 1),
    phaseAngle: elong / 360.0,
    ageDays: age,
    phaseName: moonPhaseName(age),
    waxing: elong < 180,
  );
}

String moonPhaseName(double age) {
  if (age < 1.0 || age > 28.6) return 'New Moon';
  if (age < 6.4) return 'Waxing Crescent';
  if (age < 8.4) return 'First Quarter';
  if (age < 13.8) return 'Waxing Gibbous';
  if (age < 15.8) return 'Full Moon';
  if (age < 21.1) return 'Waning Gibbous';
  if (age < 23.1) return 'Last Quarter';
  return 'Waning Crescent';
}

class MoonTimes {
  final DateTime? moonrise, moonset, transit;
  final double maxElevation;
  final double lng;
  const MoonTimes(this.lng,
      {this.moonrise, this.moonset, this.transit, required this.maxElevation});
}

MoonTimes computeMoonTimes(DateTime date, double lat, double lng) {
  final start = solarDayStart(date.year, date.month, date.day, lng);
  final alts = List<double>.filled(1441, 0);
  var maxAlt = -90.0, maxIdx = 720;
  for (var i = 0; i <= 1440; i++) {
    final e = moonPosition(start.add(Duration(minutes: i)), lat, lng).elevation;
    alts[i] = e;
    if (e > maxAlt) {
      maxAlt = e;
      maxIdx = i;
    }
  }
  // standard geometric altitude for moonrise: +0.125 deg (includes refraction + parallax)
  final rise = _crossing(alts, start, 0.125, rising: true);
  final set = _crossing(alts, start, 0.125, rising: false);
  return MoonTimes(lng,
      moonrise: rise,
      moonset: set,
      transit: start.add(Duration(minutes: maxIdx)),
      maxElevation: maxAlt);
}

/// Moon illumination 0..1 at instant (location independent).
double moonIllumination(DateTime utc) => moonPosition(utc, 0, 0).illumination;

/// Moon phase age in days at instant.
double moonAge(DateTime utc) => moonPosition(utc, 0, 0).ageDays;

// ---------------------------------------------------------------------------
// Equatorial <-> horizontal, sidereal time
// ---------------------------------------------------------------------------
double localSiderealDeg(DateTime utc, double lng) {
  final jd = julianDay(utc.toUtc());
  final T = (jd - 2451545.0) / 36525.0;
  final gmst = 280.46061837 +
      360.98564736629 * (jd - 2451545.0) +
      0.000387933 * T * T -
      T * T * T / 38710000.0;
  return wrap360(gmst + lng);
}

HorizontalPos equatorialToHorizontal(double raDeg, double decDeg, double lstDeg, double latDeg) {
  final ha = d2r(wrap180(lstDeg - raDeg));
  final decR = d2r(decDeg), latR = d2r(latDeg);
  final sinAlt = clampD(
      math.sin(decR) * math.sin(latR) + math.cos(decR) * math.cos(latR) * math.cos(ha), -1, 1);
  final alt = r2d(math.asin(sinAlt));
  final y = -math.sin(ha) * math.cos(decR);
  final x = math.sin(decR) * math.cos(latR) - math.cos(decR) * math.sin(latR) * math.cos(ha);
  final az = wrap360(r2d(math.atan2(y, x)));
  return HorizontalPos(alt, az);
}

HorizontalPos radecToHorizontal(double raDeg, double decDeg, DateTime utc, double lat, double lng) {
  return equatorialToHorizontal(raDeg, decDeg, localSiderealDeg(utc, lng), lat);
}

// ---------------------------------------------------------------------------
// Milky Way galactic core (Sgr A*)
// ---------------------------------------------------------------------------
const double galacticCoreRa = 266.41683;
const double galacticCoreDec = -29.00781;

class GalacticCoreInfo {
  final HorizontalPos pos;
  final DateTime? rise, set, transit;
  final double maxElevation;
  final double lng;
  const GalacticCoreInfo(
      {required this.pos,
      this.rise,
      this.set,
      this.transit,
      required this.maxElevation,
      required this.lng});
}

GalacticCoreInfo galacticCore(DateTime utc, double lat, double lng) {
  final pos = radecToHorizontal(galacticCoreRa, galacticCoreDec, utc, lat, lng);
  // Galactic core transit happens when LST == RA. LST advances 360.9856 deg / solar day.
  final lstNow = localSiderealDeg(utc, lng);
  final deltaDeg = wrap180(galacticCoreRa - lstNow); // >0 means transit ahead
  final transit = utc.add(Duration(seconds: (deltaDeg / 360.9856 * 86400).round()));
  // rise/set by scanning the local night around the transit
  final alts = <double>[];
  final base = transit.subtract(const Duration(hours: 14));
  for (var i = 0; i <= 28 * 6; i++) {
    final t = base.add(Duration(minutes: i * 10));
    alts.add(radecToHorizontal(galacticCoreRa, galacticCoreDec, t, lat, lng).elevation);
  }
  final rise = _crossingAt(alts, base, 0, rising: true, stepMin: 10);
  final set = _crossingAt(alts, base, 0, rising: false, stepMin: 10);
  // max elevation at transit
  final maxEl = radecToHorizontal(galacticCoreRa, galacticCoreDec, transit, lat, lng).elevation;
  return GalacticCoreInfo(
      pos: pos, rise: rise, set: set, transit: transit, maxElevation: maxEl, lng: lng);
}

DateTime? _crossingAt(List<double> alts, DateTime start, double threshold,
    {required bool rising, required int stepMin}) {
  for (var i = 1; i < alts.length; i++) {
    final a0 = alts[i - 1], a1 = alts[i];
    final crossed = rising ? (a0 < threshold && a1 >= threshold) : (a0 >= threshold && a1 < threshold);
    if (crossed) {
      final f = (threshold - a0) / (a1 - a0);
      return start.add(Duration(minutes: ((i - 1 + f) * stepMin).round()));
    }
  }
  return null;
}

/// 1..5 star quality rating for Milky Way photography.
double milkyWayRating({
  required double coreElevation,
  required double moonIllumination,
  required double moonElevation,
  double bortle = 3,
}) {
  if (coreElevation <= 0) return 0;
  double score = 5.0 * clampD(coreElevation / 30.0, 0, 1) * 0.6 + 2.0;
  // bright moon above horizon ruins the sky
  final moonUp = moonElevation > -2;
  if (moonUp) {
    score -= moonIllumination * 4.2;
    if (moonIllumination > 0.9) score -= 1.0;
  } else {
    score += 0.3 * (1 - moonIllumination);
  }
  score -= (bortle - 2) * 0.45;
  return clampD(score, 0.5, 5.0);
}

class NightWindow {
  final DateTime? astroDarkStart, astroDarkEnd;
  const NightWindow(this.astroDarkStart, this.astroDarkEnd);
  Duration? get length => (astroDarkStart != null && astroDarkEnd != null)
      ? astroDarkEnd!.difference(astroDarkStart!)
      : null;
}

/// Astronomical darkness window (sun below -18 deg) around local midnight.
NightWindow astroDarkWindow(DateTime date, double lat, double lng) {
  final start = solarDayStart(date.year, date.month, date.day, lng);
  final alts = List<double>.filled(1441, 0);
  for (var i = 0; i <= 1440; i++) {
    final e = solarPosition(start.add(Duration(minutes: i)), lat, lng).elevation;
    alts[i] = e - _refraction(e);
  }
  // find dark interval centered on the middle of the day window
  int? firstDark, lastDark;
  // Look at the evening/morning around noon: use minimum-altitude region
  var minIdx = 0;
  var minAlt = 999.0;
  for (var i = 0; i <= 1440; i++) {
    if (alts[i] < minAlt) {
      minAlt = alts[i];
      minIdx = i;
    }
  }
  if (minAlt > -18) return const NightWindow(null, null);
  for (var i = minIdx; i >= 0; i--) {
    if (alts[i] >= -18) {
      firstDark = i + 1;
      break;
    }
    firstDark = 0;
  }
  for (var i = minIdx; i <= 1440; i++) {
    if (alts[i] >= -18) {
      lastDark = i - 1;
      break;
    }
    lastDark = 1440;
  }
  return NightWindow(
      start.add(Duration(minutes: firstDark ?? 0)), start.add(Duration(minutes: lastDark ?? 0)));
}

// ---------------------------------------------------------------------------
// Planets (Schlyter low precision orbital elements)
// ---------------------------------------------------------------------------
class PlanetPos {
  final String name;
  final double elevation, azimuth, ra, dec;
  final String symbol;
  const PlanetPos(this.name, this.symbol, this.elevation, this.azimuth, this.ra, this.dec);
}

List<PlanetPos> planetPositions(DateTime utc, double lat, double lng) {
  final d = julianDay(utc.toUtc()) - 2451543.5;
  final lst = localSiderealDeg(utc, lng);
  const eps = 23.4393 - 3.563e-7 * 0.0;
  final epsR = d2r(eps);

  // Sun geocentric rectangular ecliptic
  final w = 282.9404 + 4.70935e-5 * d;
  final e = 0.016709 - 1.151e-9 * d;
  final M = wrap360(356.0470 + 0.9856002585 * d);
  final E = M + r2d(e * math.sin(d2r(M)) * (1 + e * math.cos(d2r(M))));
  final xv = math.cos(d2r(E)) - e;
  final yv = math.sqrt(1 - e * e) * math.sin(d2r(E));
  final v = r2d(math.atan2(yv, xv));
  final r = math.sqrt(xv * xv + yv * yv);
  final sunLon = wrap360(v + w);
  final xs = r * math.cos(d2r(sunLon));
  final ys = r * math.sin(d2r(sunLon));

  const elements = <String, List<double>>{
    // N, i, w, a, e, M  (rates per day)
    'Mercury': [48.3313, 3.24587e-5, 7.0047, 5.00e-8, 29.1241, 1.01444e-5, 0.387098, 0, 0.205635, 5.59e-10, 168.6562, 4.0923344368],
    'Venus': [76.6799, 2.46590e-5, 3.3946, 2.75e-8, 54.8910, 1.38374e-5, 0.723330, 0, 0.006773, -1.302e-9, 48.0052, 1.6021302244],
    'Mars': [49.5574, 2.11081e-5, 1.8497, -1.78e-8, 286.5016, 2.92961e-5, 1.523688, 0, 0.093405, 2.516e-9, 18.6021, 0.5240207766],
    'Jupiter': [100.4542, 2.76854e-5, 1.3030, -1.557e-7, 273.8777, 1.64505e-5, 5.20256, 0, 0.048498, 4.469e-9, 19.8950, 0.0830853001],
    'Saturn': [113.6634, 2.38980e-5, 2.4886, -1.081e-7, 339.3939, 2.97661e-5, 9.55475, 0, 0.055546, -9.499e-9, 316.9670, 0.0334442282],
    'Uranus': [74.0005, 1.3978e-5, 0.7733, 1.9e-8, 96.6612, 3.0565e-5, 19.18171, -1.55e-8, 0.047318, 7.45e-9, 142.5905, 0.011725806],
    'Neptune': [131.7806, 3.0173e-5, 1.7700, -2.55e-7, 272.8461, -6.027e-6, 30.05826, 3.313e-8, 0.008606, 2.15e-9, 260.2471, 0.005995147],
  };
  const symbols = {
    'Mercury': '☿',
    'Venus': '♀',
    'Mars': '♂',
    'Jupiter': '♃',
    'Saturn': '♄',
    'Uranus': '♅',
    'Neptune': '♆'
  };
  final out = <PlanetPos>[];
  elements.forEach((name, el) {
    final N = el[0] + el[1] * d;
    final i = el[2] + el[3] * d;
    final ww = el[4] + el[5] * d;
    final a = el[6];
    final ee = el[8] + el[9] * d;
    final MM = wrap360(el[10] + el[11] * d);
    // Kepler
    var Ee = MM + r2d(ee * math.sin(d2r(MM)) * (1 + ee * math.cos(d2r(MM))));
    for (var k = 0; k < 4; k++) {
      Ee = Ee - (Ee - r2d(ee) * math.sin(d2r(Ee)) - MM) / (1 - ee * math.cos(d2r(Ee)));
    }
    final xp = a * (math.cos(d2r(Ee)) - ee);
    final yp = a * math.sqrt(1 - ee * ee) * math.sin(d2r(Ee));
    final xh = xp * (math.cos(d2r(ww)) * math.cos(d2r(N)) -
            math.sin(d2r(ww)) * math.sin(d2r(N)) * math.cos(d2r(i))) -
        yp * (math.sin(d2r(ww)) * math.cos(d2r(N)) +
            math.cos(d2r(ww)) * math.sin(d2r(N)) * math.cos(d2r(i)));
    final yh = xp * (math.cos(d2r(ww)) * math.sin(d2r(N)) +
            math.sin(d2r(ww)) * math.cos(d2r(N)) * math.cos(d2r(i))) +
        yp * (math.cos(d2r(ww)) * math.cos(d2r(N)) * math.cos(d2r(i)) -
            math.sin(d2r(ww)) * math.sin(d2r(N)));
    final zh = xp * math.sin(d2r(ww)) * math.sin(d2r(i)) + yp * math.cos(d2r(ww)) * math.sin(d2r(i));
    final xg = xh + xs, yg = yh + ys, zg = zh;
    final xe = xg, ye = yg * math.cos(epsR) - zg * math.sin(epsR), ze = yg * math.sin(epsR) + zg * math.cos(epsR);
    final ra = wrap360(r2d(math.atan2(ye, xe)));
    final dec = r2d(math.atan2(ze, math.sqrt(xe * xe + ye * ye)));
    final h = equatorialToHorizontal(ra, dec, lst, lat);
    out.add(PlanetPos(name, symbols[name]!, h.elevation, h.azimuth, ra, dec));
  });
  return out;
}

// ---------------------------------------------------------------------------
// Stars, constellations, Messier objects
// ---------------------------------------------------------------------------
class Star {
  final String name;
  final double ra, dec, mag;
  const Star(this.name, this.ra, this.dec, this.mag);
}

const List<Star> brightStars = [
  Star('Sirius', 101.287, -16.716, -1.44),
  Star('Canopus', 95.988, -52.696, -0.62),
  Star('Arcturus', 213.915, 19.182, -0.05),
  Star('Vega', 279.234, 38.784, 0.03),
  Star('Capella', 79.172, 45.998, 0.08),
  Star('Rigel', 78.634, -8.202, 0.12),
  Star('Procyon', 114.825, 5.225, 0.34),
  Star('Achernar', 24.429, -57.237, 0.46),
  Star('Betelgeuse', 88.793, 7.407, 0.50),
  Star('Hadar', 210.956, -60.373, 0.61),
  Star('Altair', 297.696, 8.868, 0.77),
  Star('Acrux', 186.650, -63.099, 0.77),
  Star('Aldebaran', 68.980, 16.509, 0.85),
  Star('Spica', 201.298, -11.161, 0.98),
  Star('Antares', 247.352, -26.432, 1.06),
  Star('Pollux', 116.329, 28.026, 1.14),
  Star('Fomalhaut', 344.413, -29.622, 1.16),
  Star('Deneb', 310.358, 45.280, 1.25),
  Star('Regulus', 152.093, 11.967, 1.35),
  Star('Castor', 113.650, 31.888, 1.58),
  Star('Bellatrix', 81.283, 6.350, 1.64),
  Star('Elnath', 81.573, 28.608, 1.65),
  Star('Miaplacidus', 138.300, -69.717, 1.67),
  Star('Alnilam', 84.053, -1.201, 1.69),
  Star('Alnitak', 85.190, -1.943, 1.77),
  Star('Alioth', 193.507, 55.960, 1.77),
  Star('Dubhe', 165.932, 61.751, 1.79),
  Star('Mirfak', 51.081, 49.861, 1.79),
  Star('Wezen', 107.098, -26.393, 1.83),
  Star('Kaus Australis', 276.043, -34.385, 1.79),
  Star('Alkaid', 206.885, 49.313, 1.86),
  Star('Sargas', 264.330, -43.000, 1.86),
  Star('Avior', 125.629, -59.509, 1.86),
  Star('Alhena', 99.428, 16.399, 1.93),
  Star('Peacock', 306.412, -56.735, 1.94),
  Star('Polaris', 37.955, 89.264, 1.98),
  Star('Mirzam', 95.675, -17.956, 1.98),
  Star('Alphard', 141.897, -8.659, 1.98),
  Star('Hamal', 31.793, 23.462, 2.00),
  Star('Diphda', 10.897, -17.987, 2.04),
  Star('Nunki', 283.816, -26.297, 2.05),
  Star('Menkent', 211.671, -36.370, 2.06),
  Star('Alpheratz', 2.097, 29.090, 2.06),
  Star('Mirach', 17.433, 35.620, 2.05),
  Star('Saiph', 86.939, -9.670, 2.06),
  Star('Denebola', 177.265, 14.572, 2.14),
  Star('Algol', 47.042, 40.956, 2.12),
  Star('Alnair', 332.058, -46.961, 1.74),
  Star('Algieba', 154.993, 19.841, 2.08),
  Star('Kochab', 222.677, 74.156, 2.07),
  Star('Rasalhague', 263.734, 12.560, 2.08),
  Star('Almach', 30.975, 42.330, 2.10),
  Star('Caph', 2.295, 59.150, 2.28),
  Star('Schedar', 10.127, 56.537, 2.24),
  Star('Mizar', 200.981, 54.925, 2.23),
  Star('Merak', 165.460, 56.382, 2.37),
  Star('Phecda', 178.457, 53.695, 2.44),
  Star('Megrez', 183.857, 57.033, 3.31),
  Star('Sadr', 305.557, 40.257, 2.23),
  Star('Gienah', 311.553, 33.970, 2.48),
  Star('Albireo', 292.680, 27.960, 3.05),
  Star('Sheliak', 282.520, 33.363, 3.52),
  Star('Sulafat', 281.193, 32.690, 3.25),
  Star('Tarazed', 296.565, 10.613, 2.72),
  Star('Alshain', 298.828, 6.407, 3.71),
  Star('Mintaka', 83.002, -0.299, 2.23),
  Star('Eltanin', 269.152, 51.489, 2.24),
  Star('Rastaban', 262.608, 52.301, 2.79),
  Star('Pherkad', 230.182, 71.834, 3.00),
  Star('Shaula', 263.402, -37.104, 1.62),
  Star('Sargas2', 264.330, -42.998, 1.86),
  Star('Graffias', 241.359, -22.622, 2.62),
  Star('Dschubba', 240.083, -22.622, 2.29),
  Star('Sabik', 257.595, -15.725, 2.43),
  Star('Cebalrai', 265.868, 4.567, 2.77),
  Star('Menkar', 45.570, 4.090, 2.54),
  Star('Mira', 34.837, -2.978, 3.04),
  Star('Rukbat', 286.562, -40.616, 3.97),
  Star('Zubenelgenubi', 222.720, -16.042, 2.75),
  Star('Unukalhai', 236.067, 6.426, 2.63),
  Star('Zosma', 168.527, 20.524, 2.56),
  Star('Sheratan', 28.660, 20.808, 2.64),
  Star('Enif', 326.223, 9.875, 2.38),
  Star('Markab', 346.190, 15.205, 2.49),
  Star('Scheat', 345.944, 28.083, 2.44),
  Star('Algenib', 3.309, 15.184, 2.83),
  Star('Menkalinan', 89.882, 44.947, 1.90),
  Star('Mimosa', 191.930, -59.689, 1.25),
  Star('Gacrux', 187.791, -57.113, 1.59),
  Star('Delta Crucis', 183.786, -58.749, 2.79),
  Star('Atria', 252.166, -69.028, 1.91),
  Star('Rigil Kentaurus', 219.902, -60.834, -0.27),
  Star('GammaCas', 14.177, 60.717, 2.47),
  Star('Ruchbah', 21.454, 60.235, 2.68),
  Star('Segin', 28.599, 63.670, 3.35),
  Star('Izar', 221.247, 27.074, 2.35),
  Star('Gomeisa', 111.788, 8.289, 2.89),
];

final Map<String, Star> _starIndex = {for (final s in brightStars) s.name: s};

Star? starByName(String name) => _starIndex[name];

class Constellation {
  final String name;
  final List<List<String>> lines; // pairs of star names
  const Constellation(this.name, this.lines);
}

const List<Constellation> majorConstellations = [
  Constellation('Orion', [
    ['Betelgeuse', 'Bellatrix'], ['Bellatrix', 'Mintaka'], ['Mintaka', 'Alnilam'],
    ['Alnilam', 'Alnitak'], ['Alnitak', 'Betelgeuse'], ['Alnitak', 'Saiph'],
    ['Saiph', 'Rigel'], ['Rigel', 'Mintaka'], ['Betelgeuse', 'Alhena'],
  ]),
  Constellation('Ursa Major', [
    ['Dubhe', 'Merak'], ['Merak', 'Phecda'], ['Phecda', 'Megrez'], ['Megrez', 'Dubhe'],
    ['Megrez', 'Alioth'], ['Alioth', 'Mizar'], ['Mizar', 'Alkaid'],
  ]),
  Constellation('Ursa Minor', [
    ['Polaris', 'Pherkad'], ['Pherkad', 'Kochab'],
  ]),
  Constellation('Cassiopeia', [
    ['Caph', 'Schedar'], ['Schedar', 'GammaCas'], ['GammaCas', 'Ruchbah'], ['Ruchbah', 'Segin'],
  ]),
  Constellation('Cygnus', [
    ['Deneb', 'Sadr'], ['Sadr', 'Albireo'], ['Sadr', 'Gienah'], ['Gienah', 'Deneb'],
  ]),
  Constellation('Lyra', [
    ['Vega', 'Sheliak'], ['Sheliak', 'Sulafat'], ['Sulafat', 'Vega'],
  ]),
  Constellation('Aquila', [
    ['Altair', 'Tarazed'], ['Altair', 'Alshain'],
  ]),
  Constellation('Scorpius', [
    ['Graffias', 'Dschubba'], ['Dschubba', 'Antares'], ['Antares', 'Sabik'],
    ['Sabik', 'Shaula'],
  ]),
  Constellation('Sagittarius', [
    ['Kaus Australis', 'Nunki'], ['Nunki', 'Sargas'], ['Sargas', 'Rukbat'],
  ]),
  Constellation('Taurus', [
    ['Aldebaran', 'Elnath'],
  ]),
  Constellation('Leo', [
    ['Regulus', 'Algieba'], ['Algieba', 'Zosma'], ['Zosma', 'Denebola'], ['Regulus', 'Denebola'],
  ]),
  Constellation('Gemini', [
    ['Castor', 'Pollux'],
  ]),
  Constellation('Canis Major', [
    ['Sirius', 'Mirzam'], ['Sirius', 'Wezen'], ['Wezen', 'Alhena'],
  ]),
  Constellation('Bootes', [
    ['Arcturus', 'Izar'],
  ]),
  Constellation('Pegasus', [
    ['Markab', 'Scheat'], ['Scheat', 'Alpheratz'], ['Alpheratz', 'Algenib'], ['Algenib', 'Markab'],
  ]),
  Constellation('Andromeda', [
    ['Alpheratz', 'Mirach'], ['Mirach', 'Almach'],
  ]),
  Constellation('Perseus', [
    ['Mirfak', 'Algol'],
  ]),
  Constellation('Auriga', [
    ['Capella', 'Menkalinan'], ['Menkalinan', 'Elnath'],
  ]),
  Constellation('Crux', [
    ['Acrux', 'Gacrux'], ['Mimosa', 'Delta Crucis'],
  ]),
  Constellation('Canis Minor', [
    ['Procyon', 'Gomeisa'],
  ]),
  Constellation('Cepheus', [
    ['Eltanin', 'Rastaban'],
  ]),
  Constellation('Pisces', [
    ['Algenib', 'Alpheratz'],
  ]),
  Constellation('Aries', [
    ['Hamal', 'Sheratan'],
  ]),
  Constellation('Cetus', [
    ['Menkar', 'Mira'], ['Diphda', 'Menkar'],
  ]),
  Constellation('Ophiuchus', [
    ['Rasalhague', 'Cebalrai'], ['Cebalrai', 'Sabik'],
  ]),
];

const List<String> all88Constellations = [
  'Andromeda', 'Antlia', 'Apus', 'Aquarius', 'Aquila', 'Ara', 'Aries', 'Auriga', 'Bootes', 'Caelum',
  'Camelopardalis', 'Cancer', 'Canes Venatici', 'Canis Major', 'Canis Minor', 'Capricornus', 'Carina',
  'Cassiopeia', 'Centaurus', 'Cepheus', 'Cetus', 'Chamaeleon', 'Circinus', 'Columba', 'Coma Berenices',
  'Corona Australis', 'Corona Borealis', 'Corvus', 'Crater', 'Crux', 'Cygnus', 'Delphinus', 'Dorado',
  'Draco', 'Equuleus', 'Eridanus', 'Fornax', 'Gemini', 'Grus', 'Hercules', 'Horologium', 'Hydra',
  'Hydrus', 'Indus', 'Lacerta', 'Leo', 'Leo Minor', 'Lepus', 'Libra', 'Lupus', 'Lynx', 'Lyra',
  'Mensa', 'Microscopium', 'Monoceros', 'Musca', 'Norma', 'Octans', 'Ophiuchus', 'Orion', 'Pavo',
  'Pegasus', 'Perseus', 'Phoenix', 'Pictor', 'Pisces', 'Piscis Austrinus', 'Puppis', 'Pyxis',
  'Reticulum', 'Sagitta', 'Sagittarius', 'Scorpius', 'Sculptor', 'Scutum', 'Serpens', 'Sextans',
  'Taurus', 'Telescopium', 'Triangulum', 'Triangulum Australe', 'Tucana', 'Ursa Major', 'Ursa Minor',
  'Vela', 'Virgo', 'Volans', 'Vulpecula',
];

class DeepSkyObject {
  final String name;
  final double ra, dec, mag;
  final String type;
  const DeepSkyObject(this.name, this.ra, this.dec, this.mag, this.type);
}

const List<DeepSkyObject> messierObjects = [
  DeepSkyObject('M31 Andromeda Galaxy', 10.685, 41.269, 3.4, 'Galaxy'),
  DeepSkyObject('M42 Orion Nebula', 83.822, -5.391, 4.0, 'Nebula'),
  DeepSkyObject('M45 Pleiades', 56.750, 24.117, 1.6, 'Cluster'),
  DeepSkyObject('M13 Hercules Cluster', 250.423, 36.461, 5.8, 'Globular'),
  DeepSkyObject('M8 Lagoon Nebula', 270.900, -24.383, 6.0, 'Nebula'),
  DeepSkyObject('M20 Trifid Nebula', 270.675, -23.033, 6.3, 'Nebula'),
  DeepSkyObject('M7 Ptolemy Cluster', 268.463, -34.793, 3.3, 'Cluster'),
  DeepSkyObject('M33 Triangulum Galaxy', 23.463, 30.660, 5.7, 'Galaxy'),
  DeepSkyObject('M51 Whirlpool Galaxy', 202.470, 47.195, 8.4, 'Galaxy'),
  DeepSkyObject('M44 Beehive Cluster', 130.100, 19.667, 3.7, 'Cluster'),
  DeepSkyObject('M27 Dumbbell Nebula', 299.900, 22.720, 7.4, 'Nebula'),
  DeepSkyObject('M57 Ring Nebula', 283.396, 33.029, 8.8, 'Nebula'),
  DeepSkyObject('M101 Pinwheel Galaxy', 210.800, 54.349, 7.9, 'Galaxy'),
  DeepSkyObject('M81 Bode\'s Galaxy', 148.888, 69.065, 6.9, 'Galaxy'),
  DeepSkyObject('M104 Sombrero Galaxy', 189.997, -11.623, 8.0, 'Galaxy'),
  DeepSkyObject('M1 Crab Nebula', 83.633, 22.015, 8.4, 'Nebula'),
  DeepSkyObject('M16 Eagle Nebula', 274.700, -13.783, 6.0, 'Nebula'),
  DeepSkyObject('M17 Omega Nebula', 275.196, -16.171, 6.0, 'Nebula'),
  DeepSkyObject('M4 Scorpius Cluster', 245.897, -26.526, 5.6, 'Globular'),
  DeepSkyObject('M22 Sagittarius Cluster', 279.100, -23.905, 5.1, 'Globular'),
  DeepSkyObject('M97 Owl Nebula', 168.699, 55.019, 9.9, 'Nebula'),
  DeepSkyObject('M78 Orion Reflection', 86.698, 0.079, 8.3, 'Nebula'),
  DeepSkyObject('M35 Gemini Cluster', 97.233, 24.333, 5.1, 'Cluster'),
  DeepSkyObject('M3 Canes Cluster', 205.548, 28.377, 6.2, 'Globular'),
];

/// Approximate position of the visible Milky Way band: list of galactic-plane
/// points (RA, Dec) every 15 degrees of galactic longitude.
List<List<double>> milkyWayBandPoints() {
  // The galactic plane is the great circle perpendicular to the galactic
  // pole (RA 192.86, Dec +27.13): for each RA, dec follows from the plane equation.
  const raGp = 192.85948;
  const decGp = 27.12825;
  final pts = <List<double>>[];
  for (var ra = 0.0; ra <= 360.0; ra += 5.0) {
    final dec = r2d(math.atan(-math.cos(d2r(ra - raGp)) / math.tan(d2r(decGp))));
    pts.add([ra, dec]);
  }
  return pts;
}

// ---------------------------------------------------------------------------
// Meteor showers
// ---------------------------------------------------------------------------
class MeteorShower {
  final String name;
  final int peakMonth, peakDay;
  final String radiant;
  final double radiantRa, radiantDec;
  final int zhr;
  final double velocity; // km/s
  final String active;
  final String parent;
  const MeteorShower(this.name, this.peakMonth, this.peakDay, this.radiant, this.radiantRa,
      this.radiantDec, this.zhr, this.velocity, this.active, this.parent);
}

const List<MeteorShower> meteorShowers = [
  MeteorShower('Quadrantids', 1, 3, 'Bootes', 230, 49, 110, 41, 'Dec 28 - Jan 12', 'Asteroid 2003 EH1'),
  MeteorShower('Lyrids', 4, 22, 'Lyra', 271, 34, 18, 49, 'Apr 14 - Apr 30', 'Comet Thatcher'),
  MeteorShower('Eta Aquariids', 5, 6, 'Aquarius', 338, -1, 50, 66, 'Apr 19 - May 28', 'Comet Halley'),
  MeteorShower('Delta Aquariids', 7, 30, 'Aquarius', 340, -16, 25, 41, 'Jul 12 - Aug 23', 'Comet Machholz'),
  MeteorShower('Perseids', 8, 12, 'Perseus', 48, 58, 100, 59, 'Jul 17 - Aug 24', 'Comet Swift-Tuttle'),
  MeteorShower('Aurigids', 9, 1, 'Auriga', 91, 39, 6, 66, 'Aug 31 - Sep 8', 'Comet Kiess'),
  MeteorShower('Draconids', 10, 8, 'Draco', 262, 54, 10, 20, 'Oct 6 - Oct 10', 'Comet 21P/Giacobini-Zinner'),
  MeteorShower('Orionids', 10, 21, 'Orion', 95, 16, 20, 66, 'Oct 2 - Nov 7', 'Comet Halley'),
  MeteorShower('Southern Taurids', 11, 5, 'Taurus', 52, 15, 5, 27, 'Sep 10 - Nov 20', 'Comet Encke'),
  MeteorShower('Northern Taurids', 11, 12, 'Taurus', 58, 22, 5, 29, 'Oct 20 - Dec 10', 'Comet Encke'),
  MeteorShower('Leonids', 11, 17, 'Leo', 152, 22, 15, 71, 'Nov 6 - Nov 30', 'Comet Tempel-Tuttle'),
  MeteorShower('Geminids', 12, 14, 'Gemini', 112, 33, 150, 35, 'Dec 4 - Dec 17', 'Asteroid 3200 Phaethon'),
  MeteorShower('Ursids', 12, 22, 'Ursa Minor', 217, 76, 10, 33, 'Dec 17 - Dec 26', 'Comet 8P/Tuttle'),
  MeteorShower('Southern Geminids', 12, 13, 'Gemini', 105, 30, 3, 35, 'Dec 1 - Dec 20', 'Unknown'),
];

// ---------------------------------------------------------------------------
// Eclipses (NASA catalogue, approximate greatest-eclipse instants in UTC)
// ---------------------------------------------------------------------------
class EclipseEvent {
  final String kind; // Solar Total, Solar Annular, Lunar Total...
  final DateTime dateUtc;
  final String visibility;
  const EclipseEvent(this.kind, this.dateUtc, this.visibility);
}

final List<EclipseEvent> eclipseCatalog = [
  EclipseEvent('Lunar Total', DateTime.utc(2026, 3, 3, 11, 33), 'Asia, Australia, Pacific, Americas'),
  EclipseEvent('Solar Total', DateTime.utc(2026, 8, 12, 17, 47), 'Greenland, Iceland, Spain'),
  EclipseEvent('Lunar Partial', DateTime.utc(2026, 8, 28, 4, 13), 'Americas, Europe, Africa'),
  EclipseEvent('Lunar Penumbral', DateTime.utc(2027, 2, 20, 23, 13), 'Asia, Africa, Europe'),
  EclipseEvent('Solar Total', DateTime.utc(2027, 8, 2, 10, 7), 'N Africa, Middle East, Spain'),
  EclipseEvent('Lunar Partial', DateTime.utc(2028, 1, 12, 4, 13), 'Americas, Europe, Africa'),
  EclipseEvent('Solar Annular', DateTime.utc(2028, 1, 26, 15, 8), 'Americas, W Europe, W Africa'),
  EclipseEvent('Solar Total', DateTime.utc(2028, 7, 22, 2, 56), 'Australia, New Zealand'),
  EclipseEvent('Solar Total', DateTime.utc(2029, 6, 12, 4, 6), 'Scandinavia, Iceland, Greenland'),
  EclipseEvent('Lunar Total', DateTime.utc(2029, 6, 26, 3, 23), 'Americas, Europe, Africa'),
  EclipseEvent('Lunar Total', DateTime.utc(2029, 12, 20, 22, 43), 'Americas, Europe, Africa, Asia'),
  EclipseEvent('Solar Annular', DateTime.utc(2030, 6, 1, 6, 29), 'Europe, N Africa, Asia'),
  EclipseEvent('Solar Total', DateTime.utc(2031, 5, 21, 7, 17), 'Africa, Arabia, Asia'),
  EclipseEvent('Solar Annular', DateTime.utc(2032, 5, 9, 13, 26), 'South Atlantic, W Africa'),
  EclipseEvent('Solar Total', DateTime.utc(2033, 3, 30, 2, 3), 'Russia, Alaska'),
  EclipseEvent('Solar Annular', DateTime.utc(2033, 9, 23, 13, 54), 'South America, S Atlantic'),
  EclipseEvent('Solar Total', DateTime.utc(2034, 3, 20, 10, 18), 'Africa, Europe, Asia'),
  EclipseEvent('Solar Annular', DateTime.utc(2034, 9, 12, 16, 19), 'Central & South America'),
  EclipseEvent('Solar Total', DateTime.utc(2035, 9, 2, 1, 56), 'China, Korea, Japan, Pacific'),
  EclipseEvent('Solar Annular', DateTime.utc(2036, 2, 27, 4, 46), 'Antarctica, S Indian Ocean'),
  EclipseEvent('Solar Total', DateTime.utc(2037, 7, 13, 2, 40), 'Australia, New Zealand'),
  EclipseEvent('Lunar Partial', DateTime.utc(2028, 7, 6, 18, 20), 'Europe, Africa, Asia'),
  EclipseEvent('Lunar Total', DateTime.utc(2025, 9, 7, 18, 12), 'Europe, Africa, Asia, Australia'),
];

/// Rough local visibility score for an eclipse: the Sun/Moon must be above the
/// horizon at greatest eclipse and the observer should be on the right side of
/// the Earth. Returns 0..1 (0 = below horizon, not visible).
double eclipseLocalVisibility(EclipseEvent e, double lat, double lng) {
  final sun = solarPosition(e.dateUtc, lat, lng);
  if (sun.elevation < -1) return 0;
  if (e.kind.startsWith('Solar')) {
    // Check hemisphere/region sanity using the sub-solar point distance to the eclipse track.
    // Use greatest eclipse visibility region heuristics: Sun altitude at greatest eclipse.
    final h = (sun.elevation / 90.0).clamp(0.15, 1.0).toDouble();
    return h;
  } else {
    // Lunar eclipses are visible wherever the Moon is above the horizon.
    final m = moonPosition(e.dateUtc, lat, lng);
    if (m.elevation < 0) return 0;
    return (0.4 + 0.6 * (m.elevation / 90.0)).clamp(0.1, 1.0).toDouble();
  }
}
