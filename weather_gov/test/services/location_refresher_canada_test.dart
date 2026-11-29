import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gov/models/astro_day.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/services/astro_calculator.dart';
import 'package:weather_gov/services/location_refresher.dart';
import 'package:weather_gov/services/nws_service.dart';
import 'package:weather_gov/services/open_meteo_service.dart';
import 'package:weather_gov/services/openuv_service.dart';

import '../helpers/canada_fakes.dart';

LocationRefresher _refresher(FakeHttp nws, FakeHttp om, {FakeHttp? uv}) =>
    LocationRefresher(
      nwsService: NwsService(client: nws),
      openMeteoService: OpenMeteoService(client: om),
      openUvService: OpenUvService(client: uv ?? fakeUv()),
    );

SavedLocation _cached({
  List<AstroDay> astro = const [],
  List forecast = const [],
}) =>
    SavedLocation(
      displayName: 'Toronto, ON',
      lat: 43.65,
      lon: -79.38,
      lastAccessed: DateTime(2026, 1, 1),
      cachedForecast: [...forecast],
      cachedAlerts: const [],
      cacheTimestamp: DateTime(2026, 1, 1),
      cachedAstroData: astro,
      isPinned: true,
      postcode: 'M5H',
      countryCode: 'CA',
    );

void main() {
  group('LocationRefresher routing', () {
    test('CA calls Open-Meteo exactly once and never NWS', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();

      final r = await _refresher(nws, om).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );

      expect(om.calls, 1);
      expect(om.requests.single.host, 'api.open-meteo.com');
      expect(nws.calls, 0);
      expect(r.countryCode, 'CA');
      expect(r.cachedForecast.map((p) => p.temperature).toList(),
          [omTemp, omTemp + 1, omTemp + 2]);
    });

    test('US calls NWS once and never Open-Meteo', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();

      final r = await _refresher(nws, om).refresh(
        displayName: 'Bishop, CA',
        lat: 37.36,
        lon: -118.39,
        countryCode: 'US',
      );

      expect(nws.nwsFetches, 1);
      expect(om.calls, 0);
      expect(r.countryCode, 'US');
      expect(r.cachedForecast.single.temperature, nwsTemp);
    });

    test('countryCode omitted behaves as US', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();

      final r = await _refresher(nws, om).refresh(
        displayName: 'Bishop, CA',
        lat: 37.36,
        lon: -118.39,
      );

      expect(nws.nwsFetches, 1);
      expect(om.calls, 0);
      expect(r.countryCode, 'US');
    });

    test('any value other than CA goes to NWS', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();

      final r = await _refresher(nws, om).refresh(
        displayName: 'Somewhere',
        lat: 1,
        lon: 2,
        countryCode: 'MX',
      );

      expect(nws.nwsFetches, 1);
      expect(om.calls, 0);
      // CONTRACT QUESTION: "returned countryCode equals the argument" is read
      // literally, so an unsupported value is echoed back, not normalised.
      expect(r.countryCode, 'MX');
    });

    test('the lat/lon are passed to Open-Meteo for CA', () async {
      final om = fakeOpenMeteo();
      await _refresher(fakeNws(), om).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      final q = om.requests.single.queryParameters;
      expect(q['latitude'], '43.65');
      expect(q['longitude'], '-79.38');
    });
  });

  group('LocationRefresher CA result is merged like a US result', () {
    test('displayName is the caller\'s', () async {
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'My Toronto',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      expect(r.displayName, 'My Toronto');
    });

    test('tzOffsetHours and timeZone come from the Open-Meteo result',
        () async {
      final r = await _refresher(
              fakeNws(), fakeOpenMeteo(offsetSeconds: -25200, timezone: 'America/Edmonton'))
          .refresh(
        displayName: 'Calgary, AB',
        lat: 51.05,
        lon: -114.07,
        countryCode: 'CA',
      );
      expect(r.tzOffsetHours, -7);
      expect(r.timeZone, 'America/Edmonton');
    });

    test('alerts are empty for a Canadian location', () async {
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      expect(r.cachedAlerts, isEmpty);
    });

    test('keeps pin and postcode from the cached copy', () async {
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        cached: _cached(),
        countryCode: 'CA',
      );
      expect(r.isPinned, isTrue);
      expect(r.postcode, 'M5H');
    });

    test('an explicit postcode wins over the cached one', () async {
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        cached: _cached(),
        postcode: 'M4M',
        countryCode: 'CA',
      );
      expect(r.postcode, 'M4M');
    });

    test('keeps cached periods from the last 24 hours ahead of the new ones',
        () async {
      final recent = periodAt(forecastStart.subtract(const Duration(hours: 3)));
      final stale = periodAt(forecastStart.subtract(const Duration(hours: 30)));

      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        cached: _cached(forecast: [stale, recent]),
        countryCode: 'CA',
      );

      expect(r.cachedForecast.map((p) => p.startTime).toList(), [
        recent.startTime,
        forecastStart,
        forecastStart.add(const Duration(hours: 1)),
        forecastStart.add(const Duration(hours: 2)),
      ]);
    });

    test('lastAccessed defaults to now but can be kept', () async {
      final before = DateTime.now();
      final bumped = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON', lat: 43.65, lon: -79.38,
        cached: _cached(), countryCode: 'CA',
      );
      final kept = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON', lat: 43.65, lon: -79.38,
        cached: _cached(), countryCode: 'CA',
        lastAccessed: DateTime(2026, 1, 1),
      );
      expect(bumped.lastAccessed.isBefore(before), isFalse);
      expect(kept.lastAccessed, DateTime(2026, 1, 1));
    });

    test('astro days are calculated for the periods\' window using the result\'s tzOffsetHours',
        () async {
      // Offset -5 h (the default fake). Expected values come from the same
      // calculator the app already uses, over the window the periods cover.
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      final expected = const AstroCalculator().compute(
        lat: 43.65,
        lon: -79.38,
        windowStart: forecastStart,
        windowEnd: forecastStart.add(const Duration(hours: 3)),
        tzOffsetHours: -5,
      );

      expect(r.cachedAstroData, isNotEmpty);
      expect(r.cachedAstroData.map((d) => d.date).toList(),
          expected.map((d) => d.date).toList());
      expect(r.cachedAstroData.map((d) => d.sunrise).toList(),
          expected.map((d) => d.sunrise).toList());
      expect(r.cachedAstroData.map((d) => d.sunset).toList(),
          expected.map((d) => d.sunset).toList());
    });

    test('a different tzOffsetHours from the service shifts the astro times',
        () async {
      final east = await _refresher(fakeNws(), fakeOpenMeteo(offsetSeconds: -18000))
          .refresh(displayName: 'A', lat: 45, lon: -90, countryCode: 'CA');
      final west = await _refresher(fakeNws(), fakeOpenMeteo(offsetSeconds: -28800))
          .refresh(displayName: 'A', lat: 45, lon: -90, countryCode: 'CA');
      // Astro times are wall-clock times stored in a UTC DateTime, so the
      // time of day of sunrise moves by the offset difference (3 h). The first
      // astro day can differ between the two offsets, so compare time of day.
      Duration timeOfDay(AstroDay d) => d.sunrise!.difference(d.date);
      final diff = timeOfDay(east.cachedAstroData.first) -
          timeOfDay(west.cachedAstroData.first);
      expect(east.cachedAstroData.first.sunrise, isNotNull);
      expect(west.cachedAstroData.first.sunrise, isNotNull);
      expect(diff.inMinutes, closeTo(180, 10));
    });

    test('reuses cached UV when the UV fetch fails', () async {
      // The fake Toronto offset is -5 h; the astro day is the location's local
      // date for the first forecast hour.
      final local = forecastStart.add(const Duration(hours: -5));
      final day = DateTime.utc(local.year, local.month, local.day);

      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        cached: _cached(astro: [AstroDay(date: day, uvIndex: 6)]),
        countryCode: 'CA',
      );

      final today = r.cachedAstroData.firstWhere((d) => d.date == day);
      expect(today.uvIndex, 6);
    });

    test('a brand-new CA location starts unpinned', () async {
      final r = await _refresher(fakeNws(), fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      expect(r.isPinned, isFalse);
      expect(r.cachedForecast, hasLength(3));
    });
  });

  group('LocationRefresher failures', () {
    test('an Open-Meteo failure is rethrown as OpenMeteoException, NWS untouched',
        () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo(fail: true, status: 500);

      await expectLater(
        _refresher(nws, om).refresh(
          displayName: 'Toronto, ON',
          lat: 43.65,
          lon: -79.38,
          countryCode: 'CA',
        ),
        throwsA(isA<OpenMeteoException>()),
      );
      expect(om.calls, 1);
      expect(nws.calls, 0, reason: 'no fallback to the other service');
    });

    test('an Open-Meteo 429 keeps its own message (not swallowed or wrapped)',
        () async {
      await expectLater(
        _refresher(fakeNws(), fakeOpenMeteo(fail: true, status: 429)).refresh(
          displayName: 'Toronto, ON',
          lat: 43.65,
          lon: -79.38,
          countryCode: 'CA',
        ),
        throwsA(isA<OpenMeteoException>().having(
            (e) => e.message.toLowerCase(), 'message', contains('limit'))),
      );
    });

    test('an NWS failure for a US location throws and Open-Meteo is untouched',
        () async {
      final nws = fakeNws(fail: true);
      final om = fakeOpenMeteo();

      await expectLater(
        _refresher(nws, om).refresh(
          displayName: 'Bishop, CA',
          lat: 37.36,
          lon: -118.39,
          countryCode: 'US',
        ),
        throwsA(isNotNull),
      );
      expect(nws.calls, greaterThan(0));
      expect(om.calls, 0, reason: 'no fallback to the other service');
    });

    test('a failing NWS does not affect a CA refresh', () async {
      final nws = fakeNws(fail: true);
      final r = await _refresher(nws, fakeOpenMeteo()).refresh(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        countryCode: 'CA',
      );
      expect(r.cachedForecast, hasLength(3));
      expect(nws.calls, 0);
    });
  });
}
