import 'dart:math' as math;
import '../models/astro_day.dart';

/// Offline sun and moon times. Replaces the USNO web API.
///
/// Sun position: low-precision formulas from Meeus, *Astronomical Algorithms*
/// (ch. 25, as used by the NOAA solar calculator), good to about 0.01 degrees.
/// Moon position: the main terms of Meeus ch. 47, good to about 0.1 degrees,
/// which is about 1 minute of rise/set time.
///
/// Events are found by sampling the body's altitude through the local day and
/// refining each crossing, so days where a body never rises or sets just
/// produce no crossing instead of needing special cases.
///
/// Times are returned in the same form the chart expects: the location's wall
/// clock stored in a UTC [DateTime] (see [AstroDay]). They are shifted by the
/// one fixed [tzOffsetHours] the chart uses to place weather periods, so astro
/// bands stay lined up with the weather bars even in a week with a DST change.
class AstroCalculator {
  const AstroCalculator();

  // Sun altitude limits, in degrees.
  static const double _sunriseAlt = -0.833; // upper limb + refraction
  static const double _civilAlt = -6.0;
  // Golden / blue hour limits. Neither term has an official definition; these
  // are the most common conventions, chosen so the two bands meet at -4 with
  // no overlap. Sources: Wikipedia "Golden hour (photography)" (apps use
  // -4..+6, 0..+6 or 0..+10), Wikipedia "Blue hour" and timeanddate.com
  // "Blue hour" (blue is strongest 4-8 degrees below the horizon), and
  // photoephemeris.com "Magical Gold and Blue" (survey of app definitions).
  // The band length changes with latitude and season on its own: the sun
  // crosses a band of D degrees in about D / (15 * cos(latitude)) hours.
  static const double _goldenTopAlt = 6.0;
  static const double _goldenBottomAlt = -4.0;
  static const double _blueBottomAlt = -8.0;
  // Moon centre altitude at rise/set: -34' refraction + 15.5' semi-diameter
  // is offset by about 57' of horizontal parallax, leaving about +0.125 deg.
  static const double _moonRiseAlt = 0.125;

  /// One [AstroDay] for each calendar day (in location time) from the day of
  /// [windowStart] to the day of [windowEnd], both real instants.
  List<AstroDay> compute({
    required double lat,
    required double lon,
    required DateTime windowStart,
    required DateTime windowEnd,
    required int tzOffsetHours,
  }) {
    final offset = Duration(hours: tzOffsetHours);
    final first = windowStart.toUtc().add(offset);
    final last = windowEnd.toUtc().add(offset);
    var date = DateTime.utc(first.year, first.month, first.day);
    final lastDate = DateTime.utc(last.year, last.month, last.day);
    final days = <AstroDay>[];
    while (!date.isAfter(lastDate)) {
      days.add(_computeDay(date, lat, lon, offset));
      date = DateTime.utc(date.year, date.month, date.day + 1);
    }
    return days;
  }

  AstroDay _computeDay(DateTime date, double lat, double lon, Duration offset) {
    // Real instant of this location-day's midnight.
    final start = date.subtract(offset);
    final end = start.add(const Duration(days: 1));

    double sunAlt(DateTime t) => _sunAltitude(t, lat, lon);
    double moonAlt(DateTime t) => _moonAltitude(t, lat, lon) - _moonRiseAlt;

    DateTime? shift(DateTime? t) => t?.add(offset);
    DateTime? rising(double alt) =>
        shift(_firstCrossing(sunAlt, alt, start, end, rising: true));
    DateTime? setting(double alt) =>
        shift(_firstCrossing(sunAlt, alt, start, end, rising: false));

    final startAlt = sunAlt(start);
    final sunStartLevel = startAlt > _sunriseAlt
        ? 2
        : startAlt > _civilAlt
            ? 1
            : 0;

    final moonStartUp = moonAlt(start) > 0;

    return AstroDay(
      date: date,
      beginCivilTwilight: rising(_civilAlt),
      sunrise: rising(_sunriseAlt),
      solarNoon: shift(_solarNoon(start, lat, lon)),
      sunset: setting(_sunriseAlt),
      endCivilTwilight: setting(_civilAlt),
      moonrise: shift(_firstCrossing(moonAlt, 0, start, end, rising: true)),
      moonset: shift(_firstCrossing(moonAlt, 0, start, end, rising: false)),
      moonPhase: _phaseName(start, end),
      sunStartLevel: sunStartLevel,
      moonUpAtStart: moonStartUp,
      lightStartBand: startAlt > _goldenTopAlt
          ? 0
          : startAlt > _goldenBottomAlt
              ? 2
              : startAlt > _blueBottomAlt
                  ? 1
                  : 0,
      blueHourAmStart: rising(_blueBottomAlt),
      goldenHourAmStart: rising(_goldenBottomAlt),
      goldenHourAmEnd: rising(_goldenTopAlt),
      goldenHourPmStart: setting(_goldenTopAlt),
      goldenHourPmEnd: setting(_goldenBottomAlt),
      blueHourPmEnd: setting(_blueBottomAlt),
    );
  }

  // ---------------------------------------------------------------------------
  // Root finding
  // ---------------------------------------------------------------------------

  /// First time in [start, end) where [f] crosses [level] going up
  /// ([rising]) or down. Samples every 10 minutes, then bisects to < 1 second.
  static DateTime? _firstCrossing(
    double Function(DateTime) f,
    double level,
    DateTime start,
    DateTime end, {
    required bool rising,
  }) {
    const step = Duration(minutes: 10);
    var t0 = start;
    var v0 = f(t0) - level;
    while (t0.isBefore(end)) {
      var t1 = t0.add(step);
      if (t1.isAfter(end)) t1 = end;
      final v1 = f(t1) - level;
      final crosses = rising ? (v0 <= 0 && v1 > 0) : (v0 > 0 && v1 <= 0);
      if (crosses) return _bisect(f, level, t0, t1, rising);
      t0 = t1;
      v0 = v1;
    }
    return null;
  }

  static DateTime _bisect(double Function(DateTime) f, double level,
      DateTime lo, DateTime hi, bool rising) {
    var a = lo.millisecondsSinceEpoch;
    var b = hi.millisecondsSinceEpoch;
    while (b - a > 500) {
      final mid = (a + b) ~/ 2;
      final v = f(DateTime.fromMillisecondsSinceEpoch(mid, isUtc: true)) - level;
      final above = v > 0;
      if (above == rising) {
        b = mid;
      } else {
        a = mid;
      }
    }
    return DateTime.fromMillisecondsSinceEpoch((a + b) ~/ 2, isUtc: true);
  }

  /// Solar transit (hour angle 0) nearest local noon, or null if it falls
  /// outside the day.
  DateTime? _solarNoon(DateTime dayStart, double lat, double lon) {
    // The day starts at local midnight, so local noon is 12h later. The hour
    // angle is smooth and rises through zero at transit, so bisect it over
    // +/-4h around local noon.
    final localNoon = dayStart.millisecondsSinceEpoch + 12 * 3600 * 1000;
    double ha(int ms) => _hourAngle(
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), lon);
    var a = localNoon - 4 * 3600 * 1000;
    var b = localNoon + 4 * 3600 * 1000;
    if (!(ha(a) < 0 && ha(b) > 0)) {
      // Zone offset unusual enough that transit is not near local noon.
      a = localNoon - 12 * 3600 * 1000;
      b = localNoon + 12 * 3600 * 1000;
      if (!(ha(a) < 0 && ha(b) > 0)) return null;
    }
    while (b - a > 500) {
      final mid = (a + b) ~/ 2;
      if (ha(mid) > 0) {
        b = mid;
      } else {
        a = mid;
      }
    }
    final t = DateTime.fromMillisecondsSinceEpoch((a + b) ~/ 2, isUtc: true);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return (t.isBefore(dayStart) || !t.isBefore(dayEnd)) ? null : t;
  }

  // ---------------------------------------------------------------------------
  // Moon phase
  // ---------------------------------------------------------------------------

  /// Phase name for the day. The four principal phases are named on the day
  /// they happen (like the USNO data did); other days get the in-between name.
  static String _phaseName(DateTime start, DateTime end) {
    final e0 = _elongation(start);
    var e1 = _elongation(end);
    if (e1 < e0) e1 += 360;
    for (var q = 0; q < 4; q++) {
      final boundary = q * 90.0;
      // Check this boundary and its 360-degree wrap.
      for (final b in [boundary, boundary + 360]) {
        if (e0 < b && e1 >= b) {
          return const ['New Moon', 'First Quarter', 'Full Moon', 'Last Quarter'][q];
        }
      }
    }
    final noon = start.add(const Duration(hours: 12));
    final e = _elongation(noon);
    if (e < 90) return 'Waxing Crescent';
    if (e < 180) return 'Waxing Gibbous';
    if (e < 270) return 'Waning Gibbous';
    return 'Waning Crescent';
  }

  /// Moon-minus-sun ecliptic longitude in degrees, 0..360.
  static double _elongation(DateTime t) {
    final d = _daysSinceJ2000(t);
    final moonLon = _moonEcliptic(d).lon;
    final sunLon = _sunPosition(d).lon;
    return _normDeg(_deg(moonLon - sunLon));
  }

  // ---------------------------------------------------------------------------
  // Positions
  // ---------------------------------------------------------------------------

  static const double _rad = math.pi / 180;
  static double _deg(double r) => r / _rad;
  static double _normDeg(double d) => ((d % 360) + 360) % 360;

  static double _daysSinceJ2000(DateTime t) =>
      t.toUtc().millisecondsSinceEpoch / 86400000.0 + 2440587.5 - 2451545.0;

  /// Sun apparent ecliptic longitude (rad), right ascension, declination (rad).
  static ({double lon, double ra, double dec}) _sunPosition(double d) {
    final T = d / 36525.0;
    final l0 = 280.46646 + 36000.76983 * T;
    final m = (357.52911 + 35999.05029 * T) * _rad;
    final c = (1.914602 - 0.004817 * T) * math.sin(m) +
        0.019993 * math.sin(2 * m) +
        0.000289 * math.sin(3 * m);
    final omega = (125.04 - 1934.136 * T) * _rad;
    final lambda = (l0 + c - 0.00569 - 0.00478 * math.sin(omega)) * _rad;
    final eps = (23.439291 - 0.0130042 * T + 0.00256 * math.cos(omega)) * _rad;
    final ra = math.atan2(math.cos(eps) * math.sin(lambda), math.cos(lambda));
    final dec = math.asin(math.sin(eps) * math.sin(lambda));
    return (lon: lambda, ra: ra, dec: dec);
  }

  /// Moon ecliptic longitude (rad), plus right ascension and declination (rad).
  static ({double lon, double ra, double dec}) _moonEcliptic(double d) {
    final lm = (218.316 + 13.176396 * d) * _rad; // mean longitude
    final m = (134.963 + 13.064993 * d) * _rad; // moon mean anomaly
    final f = (93.272 + 13.229350 * d) * _rad; // argument of latitude
    final dd = (297.850 + 12.190749 * d) * _rad; // mean elongation
    final ms = (357.529 + 0.985600 * d) * _rad; // sun mean anomaly

    final lon = lm +
        _rad *
            (6.289 * math.sin(m) +
                1.274 * math.sin(2 * dd - m) +
                0.658 * math.sin(2 * dd) +
                0.214 * math.sin(2 * m) -
                0.186 * math.sin(ms) -
                0.114 * math.sin(2 * f));
    final lat = _rad *
        (5.128 * math.sin(f) +
            0.281 * math.sin(m + f) +
            0.278 * math.sin(m - f) +
            0.173 * math.sin(2 * dd - f));

    const eps = 23.4397 * _rad;
    final ra = math.atan2(
        math.sin(lon) * math.cos(eps) - math.tan(lat) * math.sin(eps),
        math.cos(lon));
    final dec = math.asin(math.sin(lat) * math.cos(eps) +
        math.cos(lat) * math.sin(eps) * math.sin(lon));
    return (lon: lon, ra: ra, dec: dec);
  }

  /// Greenwich mean sidereal time in radians.
  static double _gmst(double d) =>
      _normDeg(280.46061837 + 360.98564736629 * d) * _rad;

  /// Sun hour angle in radians, wrapped to -pi..pi.
  static double _hourAngle(DateTime t, double lon) {
    final d = _daysSinceJ2000(t);
    final ra = _sunPosition(d).ra;
    var h = _gmst(d) + lon * _rad - ra;
    h = (h + math.pi) % (2 * math.pi);
    if (h < 0) h += 2 * math.pi;
    return h - math.pi;
  }

  static double _altitude(
      double ra, double dec, double d, double lat, double lon) {
    final h = _gmst(d) + lon * _rad - ra;
    final phi = lat * _rad;
    return _deg(math.asin(math.sin(phi) * math.sin(dec) +
        math.cos(phi) * math.cos(dec) * math.cos(h)));
  }

  static double _sunAltitude(DateTime t, double lat, double lon) {
    final d = _daysSinceJ2000(t);
    final p = _sunPosition(d);
    return _altitude(p.ra, p.dec, d, lat, lon);
  }

  static double _moonAltitude(DateTime t, double lat, double lon) {
    final d = _daysSinceJ2000(t);
    final p = _moonEcliptic(d);
    return _altitude(p.ra, p.dec, d, lat, lon);
  }
}
