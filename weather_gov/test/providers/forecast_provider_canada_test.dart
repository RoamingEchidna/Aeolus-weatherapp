import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gov/providers/forecast_provider.dart';

import '../helpers/canada_fakes.dart';

const _torontoSuggestion = SuggestionResult(
  displayName: 'Toronto, ON',
  shortName: 'Toronto, ON',
  lat: 43.65,
  lon: -79.38,
  countryCode: 'CA',
);

const _bishopSuggestion = SuggestionResult(
  displayName: 'Bishop, CA',
  shortName: 'Bishop, CA',
  lat: 37.36,
  lon: -118.39,
  countryCode: 'US',
);

String _nominatimResult({required String? countryCode, String name = 'Toronto, Ontario, Canada'}) =>
    jsonEncode([
      {
        'display_name': name,
        'lat': '43.65',
        'lon': '-79.38',
        'type': 'city',
        'address': {
          if (countryCode != null) 'country_code': countryCode,
          'postcode': 'M5H',
        },
      }
    ]);

void main() {
  group('selectSuggestion routing', () {
    test('a CA suggestion uses only Open-Meteo, once, and is saved as CA',
        () async {
      final h = await makeHarness();

      await h.provider.selectSuggestion(_torontoSuggestion);

      expect(h.om.calls, 1);
      expect(h.nws.calls, 0);
      expect(h.provider.errorMessage, isNull);
      final cur = h.provider.currentLocation!;
      expect(cur.displayName, 'Toronto, ON');
      expect(cur.countryCode, 'CA');
      expect(cur.cachedForecast.map((p) => p.temperature).toList(),
          [omTemp, omTemp + 1, omTemp + 2]);
      expect(h.provider.savedLocations.single.countryCode, 'CA');
      expect(h.provider.isLoading, isFalse);
    });

    test('a US suggestion uses only NWS, once, and is saved as US', () async {
      final h = await makeHarness();

      await h.provider.selectSuggestion(_bishopSuggestion);

      expect(h.nws.nwsFetches, 1);
      expect(h.om.calls, 0);
      final cur = h.provider.currentLocation!;
      expect(cur.countryCode, 'US');
      expect(cur.cachedForecast.single.temperature, nwsTemp);
    });

    test('a suggestion built without countryCode is US (default)', () async {
      final h = await makeHarness();
      await h.provider.selectSuggestion(const SuggestionResult(
          displayName: 'Bishop, CA', shortName: 'Bishop, CA', lat: 37.36, lon: -118.39));
      expect(h.nws.nwsFetches, 1);
      expect(h.om.calls, 0);
      expect(h.provider.currentLocation!.countryCode, 'US');
    });

    test('a CA location survives the disk cache and a new provider', () async {
      final h = await makeHarness();
      await h.provider.selectSuggestion(_torontoSuggestion);

      final onDisk = h.cache.loadAll();
      expect(onDisk.single.countryCode, 'CA');
      expect(onDisk.single.cachedForecast, hasLength(3));

      final fresh = h.newProviderOnSamePrefs();
      await fresh.init();
      expect(fresh.currentLocation!.displayName, 'Toronto, ON');
      expect(fresh.currentLocation!.countryCode, 'CA');
      expect(fresh.savedLocations.single.countryCode, 'CA');
    });

    test('failure: errorMessage starts with "Error: ", nothing saved, NWS not used as a fallback',
        () async {
      final h = await makeHarness(om: fakeOpenMeteo(fail: true));

      await h.provider.selectSuggestion(_torontoSuggestion);

      expect(h.provider.errorMessage, startsWith('Error: '));
      expect(h.provider.currentLocation, isNull);
      expect(h.provider.savedLocations, isEmpty);
      expect(h.om.calls, 1);
      expect(h.nws.calls, 0);
      expect(h.provider.isLoading, isFalse);
    });

    test('a 429 from Open-Meteo shows its limit message after "Error: "',
        () async {
      final h = await makeHarness(om: fakeOpenMeteo(fail: true, status: 429));
      await h.provider.selectSuggestion(_torontoSuggestion);
      expect(h.provider.errorMessage, startsWith('Error: '));
      expect(h.provider.errorMessage!.toLowerCase(), contains('limit'));
    });
  });

  group('searchLocation routing', () {
    test('a Nominatim result in Canada uses only Open-Meteo and is saved as CA',
        () async {
      final h = await makeHarness(
          nominatim: fakeNominatim(_nominatimResult(countryCode: 'ca')));

      await h.provider.searchLocation('Toronto');

      expect(h.om.calls, 1);
      expect(h.nws.calls, 0);
      final cur = h.provider.currentLocation!;
      expect(cur.countryCode, 'CA');
      expect(cur.displayName, 'Toronto, Ontario, Canada');
      expect(cur.postcode, 'M5H');
      expect(cur.cachedForecast.first.temperature, omTemp);
      expect(h.provider.savedLocations.single.countryCode, 'CA');
      expect(h.cache.loadAll().single.countryCode, 'CA');
    });

    test('a Nominatim result in the US uses only NWS', () async {
      final h = await makeHarness(
          nominatim: fakeNominatim(_nominatimResult(
              countryCode: 'us', name: 'Bishop, California, United States')));

      await h.provider.searchLocation('Bishop');

      expect(h.nws.nwsFetches, 1);
      expect(h.om.calls, 0);
      expect(h.provider.currentLocation!.countryCode, 'US');
      expect(h.provider.currentLocation!.cachedForecast.single.temperature,
          nwsTemp);
    });

    test('a Nominatim result with no country information is treated as US',
        () async {
      final h = await makeHarness(
          nominatim: fakeNominatim(_nominatimResult(countryCode: null)));

      await h.provider.searchLocation('Somewhere');

      expect(h.nws.nwsFetches, 1);
      expect(h.om.calls, 0);
      expect(h.provider.currentLocation!.countryCode, 'US');
    });

    test('failure: errorMessage starts with "Error: ", no fallback to NWS',
        () async {
      final h = await makeHarness(
        nominatim: fakeNominatim(_nominatimResult(countryCode: 'ca')),
        om: fakeOpenMeteo(fail: true),
      );

      await h.provider.searchLocation('Toronto');

      expect(h.provider.errorMessage, startsWith('Error: '));
      expect(h.provider.currentLocation, isNull);
      expect(h.nws.calls, 0);
    });

    test('Location not found is unchanged and calls no forecast service',
        () async {
      final h = await makeHarness(nominatim: fakeNominatim('[]'));
      await h.provider.searchLocation('xyzxyz');
      expect(h.provider.errorMessage, contains('not found'));
      expect(h.om.calls, 0);
      expect(h.nws.calls, 0);
    });
  });

  group('refreshCurrentLocation routing', () {
    test('a CA current location refreshes through Open-Meteo only', () async {
      final h = await makeHarness(seed: [
        seededLocation('Toronto, ON',
            countryCode: 'CA', postcode: 'M5H', lat: 43.65, lon: -79.38),
      ]);
      await h.provider.init();
      expect(h.provider.currentLocation!.countryCode, 'CA');

      await h.provider.refreshCurrentLocation();

      expect(h.om.calls, 1);
      expect(h.nws.calls, 0);
      expect(h.provider.errorMessage, isNull);
      final cur = h.provider.currentLocation!;
      expect(cur.countryCode, 'CA');
      expect(cur.postcode, 'M5H');
      expect(cur.cachedForecast, hasLength(3));
      expect(h.provider.savedLocations.single.countryCode, 'CA');
      expect(h.cache.loadAll().single.cachedForecast, hasLength(3));
    });

    test('a US current location refreshes through NWS only', () async {
      final h = await makeHarness(seed: [
        seededLocation('Bishop, CA', lat: 37.36, lon: -118.39),
      ]);
      await h.provider.init();

      await h.provider.refreshCurrentLocation();

      expect(h.nws.nwsFetches, 1);
      expect(h.om.calls, 0);
      expect(h.provider.currentLocation!.countryCode, 'US');
      expect(h.provider.currentLocation!.cachedForecast.single.temperature,
          nwsTemp);
    });

    test('Open-Meteo failure: exact message and the cached location is kept',
        () async {
      final h = await makeHarness(
        om: fakeOpenMeteo(fail: true),
        seed: [seededLocation('Toronto, ON', countryCode: 'CA')],
      );
      await h.provider.init();

      await h.provider.refreshCurrentLocation();

      expect(h.provider.errorMessage,
          'Forecast unavailable, showing cached data');
      final cur = h.provider.currentLocation!;
      expect(cur.displayName, 'Toronto, ON');
      expect(cur.countryCode, 'CA');
      expect(cur.cachedForecast, isEmpty);
      expect(cur.cacheTimestamp, DateTime(2026, 1, 1));
      expect(h.provider.savedLocations.single.countryCode, 'CA');
      expect(h.nws.calls, 0);
      expect(h.provider.isLoading, isFalse);
    });
  });

  group('refreshPinnedLocations routing', () {
    test('mixed pinned US and CA: each uses its own service exactly once',
        () async {
      final h = await makeHarness(seed: [
        seededLocation('Bishop, CA',
            pinned: true, lastAccessed: DateTime(2026, 1, 3), lat: 37.36, lon: -118.39),
        seededLocation('Toronto, ON',
            countryCode: 'CA', pinned: true, lastAccessed: DateTime(2026, 1, 2), lat: 43.65, lon: -79.38),
        seededLocation('Calgary, AB',
            countryCode: 'CA', pinned: false, lat: 51.05, lon: -114.07),
      ]);
      await h.provider.init();
      final originalCurrent = h.provider.currentLocation!.displayName;

      await h.provider.refreshPinnedLocations();

      expect(h.nws.nwsFetches, 1, reason: 'one pinned US location');
      expect(h.om.calls, 1, reason: 'one pinned CA location');
      expect(h.provider.errorMessage, isNull);

      final byName = {
        for (final l in h.provider.savedLocations) l.displayName: l
      };
      expect(byName['Bishop, CA']!.countryCode, 'US');
      expect(byName['Bishop, CA']!.cachedForecast.single.temperature, nwsTemp);
      expect(byName['Toronto, ON']!.countryCode, 'CA');
      expect(byName['Toronto, ON']!.cachedForecast.map((p) => p.temperature).toList(),
          [omTemp, omTemp + 1, omTemp + 2]);
      // The unpinned Canadian location is not refreshed.
      expect(byName['Calgary, AB']!.cachedForecast, isEmpty);
      expect(byName['Calgary, AB']!.countryCode, 'CA');

      expect(h.provider.currentLocation!.displayName, originalCurrent);
      expect(h.cache.loadAll().length, 3);
      expect(
          {for (final l in h.cache.loadAll()) l.displayName: l.countryCode},
          {'Bishop, CA': 'US', 'Toronto, ON': 'CA', 'Calgary, AB': 'CA'});
    });

    test('two pinned CA locations: Open-Meteo twice, NWS never', () async {
      final h = await makeHarness(seed: [
        seededLocation('Toronto, ON', countryCode: 'CA', pinned: true),
        seededLocation('Calgary, AB', countryCode: 'CA', pinned: true),
      ]);
      await h.provider.init();

      await h.provider.refreshPinnedLocations();

      expect(h.om.calls, 2);
      expect(h.nws.calls, 0);
      expect(h.provider.savedLocations.every((l) => l.cachedForecast.length == 3),
          isTrue);
    });

    test('Open-Meteo failing: CA keeps its cache, US still refreshes, exact message',
        () async {
      final h = await makeHarness(
        om: fakeOpenMeteo(fail: true),
        seed: [
          seededLocation('Toronto, ON', countryCode: 'CA', pinned: true),
          seededLocation('Bishop, CA', pinned: true),
        ],
      );
      await h.provider.init();

      await h.provider.refreshPinnedLocations();

      expect(h.provider.errorMessage,
          'Some locations failed to refresh, showing cached data');
      final byName = {
        for (final l in h.provider.savedLocations) l.displayName: l
      };
      expect(byName['Toronto, ON']!.cachedForecast, isEmpty);
      expect(byName['Toronto, ON']!.cacheTimestamp, DateTime(2026, 1, 1));
      expect(byName['Toronto, ON']!.countryCode, 'CA');
      expect(byName['Bishop, CA']!.cachedForecast.single.temperature, nwsTemp);
      expect(h.om.calls, 1);
      expect(h.nws.nwsFetches, 1);
    });

    test('NWS failing: US keeps its cache, CA still refreshes, exact message',
        () async {
      final h = await makeHarness(
        nws: fakeNws(fail: true),
        seed: [
          seededLocation('Bishop, CA', pinned: true),
          seededLocation('Toronto, ON', countryCode: 'CA', pinned: true),
        ],
      );
      await h.provider.init();

      await h.provider.refreshPinnedLocations();

      expect(h.provider.errorMessage,
          'Some locations failed to refresh, showing cached data');
      final byName = {
        for (final l in h.provider.savedLocations) l.displayName: l
      };
      expect(byName['Bishop, CA']!.cachedForecast, isEmpty);
      expect(byName['Toronto, ON']!.cachedForecast, hasLength(3));
      expect(h.om.calls, 1);
    });

    test('no pinned locations calls neither service', () async {
      final h = await makeHarness(seed: [
        seededLocation('Toronto, ON', countryCode: 'CA'),
      ]);
      await h.provider.init();
      await h.provider.refreshPinnedLocations();
      expect(h.om.calls, 0);
      expect(h.nws.calls, 0);
    });
  });

  group('Pin / select keep the country', () {
    test('pinning and re-selecting a CA location keeps countryCode CA',
        () async {
      final h = await makeHarness();
      await h.provider.selectSuggestion(_torontoSuggestion);

      h.provider.pinLocation('Toronto, ON');
      expect(h.provider.savedLocations.single.countryCode, 'CA');
      h.provider.selectLocation(h.provider.savedLocations.single);
      expect(h.provider.currentLocation!.countryCode, 'CA');
      expect(h.cache.loadAll().single.countryCode, 'CA');
      expect(h.cache.loadAll().single.isPinned, isTrue);
    });
  });
}
