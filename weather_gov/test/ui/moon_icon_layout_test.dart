import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gov/models/astro_day.dart';
import 'package:weather_gov/services/astro_calculator.dart';
import 'package:weather_gov/ui/chart_rows/moon_icon_layout.dart';

// The row starts at 2026-04-01 00:00 and is 1 pixel per minute.
final _start = DateTime.utc(2026, 4, 1);
double _x(DateTime t) => t.difference(_start).inMinutes.toDouble();
DateTime _t(int day, int h, [int m = 0]) => DateTime.utc(2026, 4, day, h, m);
AstroDay _day(int d,
        {DateTime? rise, DateTime? set, bool? upAtStart, String? phase}) =>
    AstroDay(
      date: DateTime.utc(2026, 4, d),
      sunStartLevel: 0,
      moonrise: rise,
      moonset: set,
      moonUpAtStart: upAtStart ?? false,
      moonPhase: phase,
    );

List<MoonIconSpot> _layout(List<AstroDay> days, {int widthDays = 3}) =>
    layoutMoonIcons(
        days: days, xFor: _x, totalWidth: widthDays * 1440.0, iconSize: 18);

void main() {
  test('a normal pass gets one icon in the middle of rise and set', () {
    final spots = _layout([_day(1, rise: _t(1, 10), set: _t(1, 18))]);
    expect(spots, hasLength(1));
    expect(spots.single.centerX, closeTo(_x(_t(1, 14)), 0.01));
  });

  test('a pass that crosses midnight gets one icon, not two', () {
    final spots = _layout([
      _day(1, rise: _t(1, 22)),
      _day(2, set: _t(2, 4), rise: _t(2, 23)),
      _day(3, set: _t(3, 5)),
    ]);
    expect(spots, hasLength(2));
    // 22:00 to 04:00 next day: middle is 01:00 on the 2nd.
    expect(spots[0].centerX, closeTo(_x(_t(2, 1)), 0.01));
    // 23:00 on the 2nd to 05:00 on the 3rd: middle is 02:00 on the 3rd.
    expect(spots[1].centerX, closeTo(_x(_t(3, 2)), 0.01));
  });

  test('the icon shows the phase of the day its middle falls in', () {
    final spots = _layout([
      _day(1, rise: _t(1, 22), phase: 'Full Moon'),
      _day(2, set: _t(2, 4), phase: 'Waning Gibbous'),
    ]);
    expect(spots.single.phase, 'Waning Gibbous');
  });

  test('a day with no moonrise does not lose or misplace its icon', () {
    // The moon rises late on the 5th and sets the next morning; the 6th has
    // a set but no rise.
    final spots = _layout([
      _day(5, rise: _t(5, 23, 37), set: _t(5, 8, 11)),
      _day(6, set: _t(6, 8, 48)),
      _day(7, rise: _t(7, 0, 36), set: _t(7, 9, 32)),
    ], widthDays: 7);
    // Passes: [5th 23:37 -> 6th 08:48] and [7th 00:36 -> 7th 09:32]; the
    // very first event (5th 08:11 set) belongs to a pass that began earlier.
    final xs = spots.map((s) => s.centerX).toList();
    expect(xs, hasLength(3));
    // The middle one sits between the 5th 23:37 rise and the 6th 08:48 set.
    expect(xs[1], greaterThan(_x(_t(5, 23, 37))));
    expect(xs[1], lessThan(_x(_t(6, 8, 48))));
    expect(xs[1], closeTo(_x(_t(6, 4, 12)), 1));
  });

  test('a pass that starts before the data: icon in the middle of what shows',
      () {
    // First event is a set at 06:00 on the 1st; the rise is not in the data.
    final spots = _layout([_day(1, set: _t(1, 6), upAtStart: true)]);
    expect(spots, hasLength(1));
    // Visible part is 00:00 to 06:00, middle at 03:00.
    expect(spots.single.centerX, closeTo(_x(_t(1, 3)), 0.01));
  });

  test('a pass that runs past the end of the data: middle of what shows', () {
    // Rises 21:00 on the 3rd, the row ends at midnight (end of the 3rd).
    final spots = _layout([_day(3, rise: _t(3, 21))]);
    expect(spots, hasLength(1));
    expect(spots.single.centerX, closeTo((_x(_t(3, 21)) + 3 * 1440) / 2, 0.01));
  });

  test('an icon that would be off the end is kept just inside the box', () {
    // The pass is mostly after the end, so its middle is past the edge.
    final spots = _layout([_day(3, rise: _t(3, 23, 50))]);
    expect(spots, hasLength(1));
    // Half the icon (9) plus the 2px inset from the right edge.
    expect(spots.single.centerX, closeTo(3 * 1440 - 11, 0.01));
  });

  test('an icon whose middle is before the start is kept just inside', () {
    // The moon rose 10 hours before the row starts and sets 1 hour in.
    final spots = layoutMoonIcons(
      days: [_day(1, set: _t(1, 1), upAtStart: true)],
      xFor: (t) => _x(t) + 600, // the row starts 10h into the pass
      totalWidth: 3 * 1440,
    );
    expect(spots, hasLength(1));
    expect(spots.single.centerX, greaterThanOrEqualTo(11));
  });

  test('an icon is never on the edge line, however it falls', () {
    final spots = _layout([
      _day(1, set: _t(1, 0, 5), upAtStart: true),
      _day(3, rise: _t(3, 23, 58)),
    ]);
    expect(spots, isNotEmpty);
    for (final s in spots) {
      expect(s.centerX, greaterThanOrEqualTo(11));
      expect(s.centerX, lessThanOrEqualTo(3 * 1440 - 11));
    }
  });

  test('a pass with nothing on screen gets no icon', () {
    final spots = layoutMoonIcons(
      days: [_day(1, rise: _t(1, 10), set: _t(1, 18))],
      xFor: (t) => _x(t) - 5000, // the whole pass is left of the row
      totalWidth: 3 * 1440,
    );
    expect(spots, isEmpty);
  });

  test('moon up the whole time with no rise or set: one icon in the middle',
      () {
    final spots = _layout([_day(1, upAtStart: true), _day(2), _day(3)]);
    expect(spots, hasLength(1));
    expect(spots.single.centerX, closeTo(3 * 1440 / 2, 0.01));
  });

  test('moon down the whole time: no icon', () {
    expect(_layout([_day(1), _day(2), _day(3)]), isEmpty);
  });

  test('no days, or only placeholder days: no icons', () {
    expect(_layout(const []), isEmpty);
    expect(_layout([AstroDay.sentinel(DateTime.utc(2026, 4, 1))]), isEmpty);
  });

  test('a week of real Washington DC moon times: one icon per pass, in order',
      () {
    final days = const AstroCalculator().compute(
      lat: 38.9,
      lon: -77.0,
      windowStart: DateTime.utc(2026, 4, 1, 4), // local midnight, EDT
      windowEnd: DateTime.utc(2026, 4, 8, 3),
      tzOffsetHours: -4,
    );
    expect(days.length, 7);
    final spots = layoutMoonIcons(
      days: days,
      xFor: (t) => t.difference(days.first.date).inMinutes / 60.0 * 24.0,
      totalWidth: 7 * 24 * 24.0,
    );
    // The moon was up on 7 evenings/mornings; a pass that rose before the
    // first midnight or sets after the last one still counts once.
    expect(spots.length, inInclusiveRange(7, 8));
    for (var i = 1; i < spots.length; i++) {
      expect(spots[i].centerX, greaterThan(spots[i - 1].centerX));
    }
    for (final s in spots) {
      expect(s.centerX, greaterThanOrEqualTo(11));
      expect(s.centerX, lessThanOrEqualTo(7 * 24 * 24.0 - 11));
    }
  });

  group('the moon stays up for several days', () {
    test('rises on day 1 and does not set within the data: middle of what shows',
        () {
      final spots = _layout([_day(1, rise: _t(1, 12)), _day(2, upAtStart: true), _day(3, upAtStart: true)]);
      expect(spots, hasLength(1));
      expect(spots.single.centerX,
          closeTo((_x(_t(1, 12)) + 3 * 1440) / 2, 0.01));
    });

    test('rises on day 1 and sets on day 6: one icon, in the middle of all of it',
        () {
      final days = [
        _day(1, rise: _t(1, 12)),
        for (var d = 2; d <= 5; d++) _day(d, upAtStart: true),
        _day(6, set: _t(6, 12), upAtStart: true),
        _day(7),
      ];
      final spots = _layout(days, widthDays: 7);
      expect(spots, hasLength(1));
      // 5 days from noon on the 1st to noon on the 6th: the middle is 2.5
      // days in, which is midnight at the start of the 4th.
      expect(spots.single.centerX, closeTo(_x(_t(4, 0)), 0.01));
    });

    test('already up at the start and sets on day 5: middle of what shows', () {
      final spots = _layout([
        _day(1, upAtStart: true),
        _day(2, upAtStart: true),
        _day(3, upAtStart: true),
        _day(4, upAtStart: true),
        _day(5, set: _t(5, 12), upAtStart: true),
      ], widthDays: 5);
      expect(spots, hasLength(1));
      expect(spots.single.centerX, closeTo(_x(_t(5, 12)) / 2, 0.01));
    });

    test('real data near the North Pole, December 2026', () {
      // Utqiagvik, Alaska. Per the calculator: the moon is below the horizon
      // for 8 days from Dec 5, and up from Dec 19 11:30 to Dec 26 14:24
      // without a gap.
      final days = const AstroCalculator().compute(
        lat: 71.29,
        lon: -156.79,
        windowStart: DateTime.utc(2026, 12, 1, 9),
        windowEnd: DateTime.utc(2026, 12, 30, 9),
        tzOffsetHours: -9,
      );
      double xf(DateTime t) =>
          t.difference(days.first.date).inMinutes / 60.0 * 24.0;
      final width = days.length * 24 * 24.0;
      final spots = layoutMoonIcons(days: days, xFor: xf, totalWidth: width);

      DateTime rise(int d) => days.firstWhere((x) => x.date.day == d).moonrise!;
      DateTime set(int d) => days.firstWhere((x) => x.date.day == d).moonset!;

      // The long pass: Dec 19 rise to Dec 26 set.
      final a = xf(rise(19));
      final b = xf(set(26));
      final inside = spots.where((s) => s.centerX > a && s.centerX < b).toList();
      expect(inside, hasLength(1), reason: 'one icon for a 7-day pass');
      expect(inside.single.centerX, closeTo((a + b) / 2, 1.0));

      // The moon is down from Dec 4 12:44 to Dec 13 15:19: no icon there.
      final down0 = xf(set(4));
      final down1 = xf(rise(13));
      expect(
          spots.where((s) => s.centerX > down0 && s.centerX < down1), isEmpty);

      // Every icon is inside the row, and they run left to right.
      for (var i = 0; i < spots.length; i++) {
        expect(spots[i].centerX, inInclusiveRange(11, width - 11));
        if (i > 0) expect(spots[i].centerX, greaterThan(spots[i - 1].centerX));
      }
      // One icon per pass, not per day: the 8 quiet days and the 7 days of the
      // long pass add up to 15 days that would have had icons or gaps.
      expect(spots.length, lessThan(days.length - 10));
    });
  });
}
