import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gov/models/astro_day.dart';
import 'package:weather_gov/services/astro_calculator.dart';

const _calc = AstroCalculator();

/// Minutes between two wall-clock times, ignoring the date part's offset.
int _minDiff(DateTime? actual, DateTime expected) {
  expect(actual, isNotNull);
  return actual!.difference(expected).inMinutes.abs();
}

AstroDay _one({
  required double lat,
  required double lon,
  required int y,
  required int m,
  required int d,
  required int tz,
}) {
  // Noon local time, expressed as a real instant.
  final noon = DateTime.utc(y, m, d, 12).subtract(Duration(hours: tz));
  final days = _calc.compute(
    lat: lat,
    lon: lon,
    windowStart: noon,
    windowEnd: noon,
    tzOffsetHours: tz,
  );
  expect(days.length, 1);
  return days.first;
}

void main() {
  group('AstroCalculator', () {
    test('Washington DC 2026-04-07 matches published USNO times', () {
      // Values taken from the USNO API response used by the old tests.
      final day =
          _one(lat: 38.9, lon: -77.0, y: 2026, m: 4, d: 7, tz: -4);
      expect(day.isSentinel, isFalse);
      expect(_minDiff(day.beginCivilTwilight, DateTime.utc(2026, 4, 7, 6, 16)), lessThanOrEqualTo(2));
      expect(_minDiff(day.sunrise, DateTime.utc(2026, 4, 7, 6, 43)), lessThanOrEqualTo(2));
      expect(_minDiff(day.solarNoon, DateTime.utc(2026, 4, 7, 13, 10)), lessThanOrEqualTo(2));
      expect(_minDiff(day.sunset, DateTime.utc(2026, 4, 7, 19, 38)), lessThanOrEqualTo(2));
      expect(_minDiff(day.endCivilTwilight, DateTime.utc(2026, 4, 7, 20, 5)), lessThanOrEqualTo(2));
      // Moon times from timeanddate.com, Washington DC, April 2026.
      expect(_minDiff(day.moonrise, DateTime.utc(2026, 4, 7, 0, 36)), lessThanOrEqualTo(2));
      expect(_minDiff(day.moonset, DateTime.utc(2026, 4, 7, 9, 32)), lessThanOrEqualTo(2));
    });

    test('Washington DC moon times match timeanddate for 1-9 April 2026', () {
      // (day, rise hh:mm or null, set hh:mm), EDT.
      const published = <(int, String?, String)>[
        (1, '19:25', '06:27'),
        (2, '20:28', '06:50'),
        (3, '21:31', '07:14'),
        (4, '22:34', '07:40'),
        (5, '23:37', '08:11'),
        (6, null, '08:48'),
        (7, '00:36', '09:32'),
        (8, '01:31', '10:22'),
        (9, '02:19', '11:19'),
      ];
      DateTime at(int d, String hhmm) {
        final p = hhmm.split(':');
        return DateTime.utc(2026, 4, d, int.parse(p[0]), int.parse(p[1]));
      }

      for (final (d, rise, set) in published) {
        final day = _one(lat: 38.9, lon: -77.0, y: 2026, m: 4, d: d, tz: -4);
        if (rise == null) {
          expect(day.moonrise, isNull, reason: 'no moonrise on April $d');
        } else {
          expect(_minDiff(day.moonrise, at(d, rise)), lessThanOrEqualTo(3),
              reason: 'moonrise April $d');
        }
        expect(_minDiff(day.moonset, at(d, set)), lessThanOrEqualTo(3),
            reason: 'moonset April $d');
      }
    });

    test('returns one day per calendar date in the window', () {
      final start = DateTime.utc(2026, 4, 7, 12);
      final days = _calc.compute(
        lat: 38.9,
        lon: -77.0,
        windowStart: start,
        windowEnd: start.add(const Duration(days: 3)),
        tzOffsetHours: 0,
      );
      expect(days.length, 4);
      expect(days.first.date, DateTime.utc(2026, 4, 7));
      expect(days.last.date, DateTime.utc(2026, 4, 10));
    });

    test('golden and blue hour bands are ordered and do not overlap', () {
      final day =
          _one(lat: 38.9, lon: -77.0, y: 2026, m: 4, d: 7, tz: -4);
      final am = [
        day.blueHourAmStart!,
        day.goldenHourAmStart!,
        day.goldenHourAmEnd!,
      ];
      final pm = [
        day.goldenHourPmStart!,
        day.goldenHourPmEnd!,
        day.blueHourPmEnd!,
      ];
      expect(am[0].isBefore(am[1]), isTrue);
      expect(am[1].isBefore(am[2]), isTrue);
      expect(pm[0].isBefore(pm[1]), isTrue);
      expect(pm[1].isBefore(pm[2]), isTrue);
      expect(am[2].isBefore(day.solarNoon!), isTrue);
      expect(day.solarNoon!.isBefore(pm[0]), isTrue);
      // Blue hour lasts roughly 20 to 30 minutes at mid-latitudes.
      final blue = am[1].difference(am[0]).inMinutes;
      expect(blue, inInclusiveRange(15, 35));
    });

    test('blue hour length follows latitude like timeanddate says', () {
      // timeanddate.com: about 16 min at the equator, about 30 near 60 N,
      // in March.
      int blueMinutes(double lat) {
        final day = _one(lat: lat, lon: 0, y: 2026, m: 3, d: 20, tz: 0);
        return day.goldenHourAmStart!
            .difference(day.blueHourAmStart!)
            .inMinutes;
      }

      expect(blueMinutes(0), inInclusiveRange(14, 18));
      expect(blueMinutes(60), inInclusiveRange(27, 36));
    });

    test('DST change: astro times stay on the chart offset, one real day apart',
        () {
      // US DST began 2026-03-08. The chart uses one fixed offset for the
      // week, so sunrise must move by only the real shift (about 1-2 min a
      // day), not jump an hour.
      final before =
          _one(lat: 41.9, lon: -87.6, y: 2026, m: 3, d: 7, tz: -6);
      final after =
          _one(lat: 41.9, lon: -87.6, y: 2026, m: 3, d: 8, tz: -6);
      final jump = after.sunrise!
          .difference(before.sunrise!.add(const Duration(days: 1)))
          .inMinutes
          .abs();
      expect(jump, lessThan(5));
    });

    test('Arizona (no DST) and Hawaii work', () {
      final phoenix =
          _one(lat: 33.45, lon: -112.07, y: 2026, m: 7, d: 1, tz: -7);
      expect(phoenix.sunrise!.hour, inInclusiveRange(5, 6));
      expect(phoenix.sunset!.hour, inInclusiveRange(19, 20));
      final honolulu =
          _one(lat: 21.3, lon: -157.86, y: 2026, m: 7, d: 1, tz: -10);
      expect(honolulu.sunrise!.hour, inInclusiveRange(5, 6));
      expect(honolulu.sunset!.hour, inInclusiveRange(18, 19));
    });

    test('far-north summer: sun never sets, no stripes', () {
      // Utqiagvik, Alaska, early July: the sun stays up all day.
      final day =
          _one(lat: 71.29, lon: -156.79, y: 2026, m: 7, d: 1, tz: -8);
      expect(day.isSentinel, isFalse);
      expect(day.sunStartLevel, 2);
      expect(day.sunrise, isNull);
      expect(day.sunset, isNull);
      expect(day.solarNoon, isNotNull);
    });

    test('far-north winter: sun never rises, no stripes', () {
      // Utqiagvik, Alaska, mid-December: polar night.
      final day =
          _one(lat: 71.29, lon: -156.79, y: 2026, m: 12, d: 21, tz: -9);
      expect(day.isSentinel, isFalse);
      expect(day.sunrise, isNull);
      expect(day.sunset, isNull);
      expect(day.sunStartLevel, isNotNull);
    });

    test('high-latitude summer: civil twilight never ends', () {
      // Fairbanks, early June: the sun sets but never drops below -6.
      final day =
          _one(lat: 64.84, lon: -147.72, y: 2026, m: 6, d: 15, tz: -8);
      expect(day.sunrise, isNotNull);
      expect(day.sunset, isNotNull);
      expect(day.beginCivilTwilight, isNull);
      expect(day.endCivilTwilight, isNull);
      // Level at midnight is twilight or day, depending on the longitude.
      expect(day.sunStartLevel, inInclusiveRange(1, 2));
    });

    test('a day where the moon rises but does not set has a null moonset', () {
      // Over a month the moon misses a rise or a set on a few days.
      final start = DateTime.utc(2026, 4, 1, 12);
      final days = _calc.compute(
        lat: 38.9,
        lon: -77.0,
        windowStart: start,
        windowEnd: start.add(const Duration(days: 30)),
        tzOffsetHours: -4,
      );
      expect(days.any((d) => d.moonrise == null || d.moonset == null), isTrue);
      for (final d in days) {
        expect(d.moonUpAtStart, isNotNull);
        expect(d.isSentinel, isFalse);
      }
    });

    test('moon phase names land on the right days', () {
      // timeanddate.com, Washington DC, April 2026 (EDT): Full Moon Apr 1,
      // Last Quarter Apr 10, New Moon Apr 17, First Quarter Apr 23.
      String phase(int d) =>
          _one(lat: 38.9, lon: -77.0, y: 2026, m: 4, d: d, tz: -4).moonPhase!;
      expect(phase(1), 'Full Moon');
      expect(phase(3), 'Waning Gibbous');
      expect(phase(10), 'Last Quarter');
      expect(phase(13), 'Waning Crescent');
      expect(phase(17), 'New Moon');
      expect(phase(20), 'Waxing Crescent');
      expect(phase(23), 'First Quarter');
      expect(phase(27), 'Waxing Gibbous');
    });
  });
}
