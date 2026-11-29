import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/services/cache_service.dart';
import 'package:weather_gov/services/location_refresher.dart';
import 'package:weather_gov/services/nws_service.dart';
import 'package:weather_gov/services/open_meteo_service.dart';
import 'package:weather_gov/services/openuv_service.dart';
import 'package:weather_gov/services/pinned_sync.dart';

import '../helpers/canada_fakes.dart';

LocationRefresher _refresher(FakeHttp nws, FakeHttp om) => LocationRefresher(
      nwsService: NwsService(client: nws),
      openMeteoService: OpenMeteoService(client: om),
      openUvService: OpenUvService(client: fakeUv()),
    );

Future<CacheService> _cacheWith(List<SavedLocation> seed) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final cache = CacheService(prefs);
  cache.saveAll(seed);
  return cache;
}

SavedLocation _ca(String name,
        {DateTime? lastAccessed, String? postcode, bool pinned = true}) =>
    seededLocation(name,
        countryCode: 'CA',
        pinned: pinned,
        lastAccessed: lastAccessed,
        postcode: postcode,
        lat: 43.65,
        lon: -79.38);

SavedLocation _us(String name,
        {DateTime? lastAccessed, String? postcode, bool pinned = true}) =>
    seededLocation(name,
        pinned: pinned,
        lastAccessed: lastAccessed,
        postcode: postcode,
        lat: 37.36,
        lon: -118.39);

Map<String, SavedLocation> _byName(CacheService c) =>
    {for (final l in c.loadAll()) l.displayName: l};

void main() {
  group('syncPinnedLocations routing', () {
    test('an empty list returns false and calls nothing', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();
      final cache = await _cacheWith([]);
      var updates = 0;

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: const [],
        onUpdated: (_) async => updates++,
      );

      expect(failed, isFalse);
      expect(nws.calls, 0);
      expect(om.calls, 0);
      expect(updates, 0);
    });

    test('a CA location uses Open-Meteo once and never NWS', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();
      final loc = _ca('Toronto, ON');
      final cache = await _cacheWith([loc]);

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: [loc],
      );

      expect(failed, isFalse);
      expect(om.calls, 1);
      expect(nws.calls, 0);
      final saved = _byName(cache)['Toronto, ON']!;
      expect(saved.countryCode, 'CA');
      expect(saved.cachedForecast.map((p) => p.temperature).toList(),
          [omTemp, omTemp + 1, omTemp + 2]);
    });

    test('a US location uses NWS once and never Open-Meteo', () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();
      final loc = _us('Bishop, CA');
      final cache = await _cacheWith([loc]);

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: [loc],
      );

      expect(failed, isFalse);
      expect(nws.nwsFetches, 1);
      expect(om.calls, 0);
      final saved = _byName(cache)['Bishop, CA']!;
      expect(saved.countryCode, 'US');
      expect(saved.cachedForecast.single.temperature, nwsTemp);
    });

    test('a mixed list: each location goes to its own service, all saved',
        () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo();
      final locs = [_us('Bishop, CA'), _ca('Toronto, ON'), _ca('Calgary, AB')];
      final cache = await _cacheWith(locs);

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: locs,
      );

      expect(failed, isFalse);
      expect(nws.nwsFetches, 1);
      expect(om.calls, 2);
      final saved = _byName(cache);
      expect(saved.keys.toSet(), {'Bishop, CA', 'Toronto, ON', 'Calgary, AB'});
      expect(saved['Bishop, CA']!.countryCode, 'US');
      expect(saved['Bishop, CA']!.cachedForecast.single.temperature, nwsTemp);
      expect(saved['Toronto, ON']!.countryCode, 'CA');
      expect(saved['Toronto, ON']!.cachedForecast, hasLength(3));
      expect(saved['Calgary, AB']!.countryCode, 'CA');
      expect(saved['Calgary, AB']!.cachedForecast, hasLength(3));
    });

    test('the location\'s own lat/lon go to the service', () async {
      final om = fakeOpenMeteo();
      final loc = _ca('Toronto, ON');
      final cache = await _cacheWith([loc]);
      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), om),
        cacheService: cache,
        locations: [loc],
      );
      final q = om.requests.single.queryParameters;
      expect(q['latitude'], '43.65');
      expect(q['longitude'], '-79.38');
    });
  });

  group('syncPinnedLocations failures', () {
    test('Open-Meteo failing: returns true, the failed CA keeps its cache, the US after it is still refreshed, no NWS fallback for CA',
        () async {
      final nws = fakeNws();
      final om = fakeOpenMeteo(fail: true);
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA')];
      final cache = await _cacheWith(locs);

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: locs,
      );

      expect(failed, isTrue);
      expect(om.calls, 1);
      expect(nws.nwsFetches, 1, reason: 'only the US location');
      final saved = _byName(cache);
      expect(saved['Toronto, ON']!.cachedForecast, isEmpty);
      expect(saved['Toronto, ON']!.cacheTimestamp, DateTime(2026, 1, 1));
      expect(saved['Bishop, CA']!.cachedForecast.single.temperature, nwsTemp);
    });

    test('NWS failing (US first): returns true, the CA after it is still refreshed, no Open-Meteo fallback for US',
        () async {
      final nws = fakeNws(fail: true);
      final om = fakeOpenMeteo();
      final locs = [_us('Bishop, CA'), _ca('Toronto, ON')];
      final cache = await _cacheWith(locs);

      final failed = await syncPinnedLocations(
        refresher: _refresher(nws, om),
        cacheService: cache,
        locations: locs,
      );

      expect(failed, isTrue);
      expect(om.calls, 1, reason: 'only the CA location');
      final saved = _byName(cache);
      expect(saved['Bishop, CA']!.cachedForecast, isEmpty);
      expect(saved['Toronto, ON']!.cachedForecast, hasLength(3));
    });

    test('everything failing returns true and changes nothing', () async {
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA')];
      final cache = await _cacheWith(locs);

      final failed = await syncPinnedLocations(
        refresher: _refresher(fakeNws(fail: true), fakeOpenMeteo(fail: true)),
        cacheService: cache,
        locations: locs,
      );

      expect(failed, isTrue);
      expect(_byName(cache).values.every((l) => l.cachedForecast.isEmpty),
          isTrue);
    });

    test('all succeeding returns false (not true)', () async {
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA')];
      final cache = await _cacheWith(locs);
      final failed = await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: locs,
      );
      expect(failed, isFalse);
    });
  });

  group('syncPinnedLocations saving', () {
    test('lastAccessed is preserved in the saved copy and the callback copy',
        () async {
      final old = DateTime(2026, 1, 5);
      final loc = _ca('Toronto, ON', lastAccessed: old);
      final cache = await _cacheWith([loc]);
      SavedLocation? passed;

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [loc],
        onUpdated: (u) async => passed = u,
      );

      expect(_byName(cache)['Toronto, ON']!.lastAccessed, old);
      expect(passed!.lastAccessed, old);
    });

    test('pin and postcode of the cached copy are kept', () async {
      final loc = _ca('Toronto, ON', postcode: 'M5H');
      final cache = await _cacheWith([loc]);

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [loc],
      );

      final saved = _byName(cache)['Toronto, ON']!;
      expect(saved.isPinned, isTrue);
      expect(saved.postcode, 'M5H');
    });

    test('the location is passed as the cached copy: its last 24 h of periods are kept',
        () async {
      final recent = periodAt(forecastStart.subtract(const Duration(hours: 3)));
      final loc = _ca('Toronto, ON').copyWith(cachedForecast: [recent]);
      final cache = await _cacheWith([loc]);

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [loc],
      );

      final saved = _byName(cache)['Toronto, ON']!;
      expect(saved.cachedForecast.first.startTime, recent.startTime);
      expect(saved.cachedForecast, hasLength(4));
    });

    test('locations not in the list stay in the cache untouched', () async {
      final pinned = _ca('Toronto, ON');
      final other = _us('Denver, CO', pinned: false);
      final cache = await _cacheWith([pinned, other]);
      final nws = fakeNws();

      await syncPinnedLocations(
        refresher: _refresher(nws, fakeOpenMeteo()),
        cacheService: cache,
        locations: [pinned],
      );

      expect(nws.calls, 0);
      final saved = _byName(cache);
      expect(saved.keys.toSet(), {'Toronto, ON', 'Denver, CO'});
      expect(saved['Denver, CO']!.cachedForecast, isEmpty);
    });

    test('the cache is re-read before each save: an entry added meanwhile is not lost',
        () async {
      final a = _ca('Toronto, ON');
      final b = _us('Bishop, CA');
      final cache = await _cacheWith([a, b]);
      var first = true;

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [a, b],
        onUpdated: (_) async {
          if (first) {
            first = false;
            // The app saves a new location while the sync is running.
            cache.saveAll([
              ...cache.loadAll(),
              seededLocation('Added Meanwhile, XX'),
            ]);
          }
        },
      );

      final saved = _byName(cache);
      expect(saved.keys.toSet(),
          {'Toronto, ON', 'Bishop, CA', 'Added Meanwhile, XX'});
      expect(saved['Bishop, CA']!.cachedForecast, isNotEmpty);
    });

    test('a location the app deleted meanwhile is not required to exist; refreshed one is re-added by name',
        () async {
      // CONTRACT QUESTION: no spec says what happens to a location removed
      // from the cache mid-sync. Current behaviour (addOrUpdate) re-adds it.
      final a = _ca('Toronto, ON');
      final cache = await _cacheWith([]);

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [a],
      );

      expect(_byName(cache).keys, contains('Toronto, ON'));
    });
  });

  group('syncPinnedLocations onUpdated', () {
    test('called once per successful location, in order, with the updated copy',
        () async {
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA'), _ca('Calgary, AB')];
      final cache = await _cacheWith(locs);
      final seen = <SavedLocation>[];

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: locs,
        onUpdated: (u) async => seen.add(u),
      );

      expect(seen.map((l) => l.displayName).toList(),
          ['Toronto, ON', 'Bishop, CA', 'Calgary, AB']);
      expect(seen.map((l) => l.countryCode).toList(), ['CA', 'US', 'CA']);
      expect(seen[0].cachedForecast, hasLength(3));
      expect(seen[1].cachedForecast.single.temperature, nwsTemp);
    });

    test('not called for a failed location', () async {
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA')];
      final cache = await _cacheWith(locs);
      final seen = <String>[];

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo(fail: true)),
        cacheService: cache,
        locations: locs,
        onUpdated: (u) async => seen.add(u.displayName),
      );

      expect(seen, ['Bishop, CA']);
    });

    test('the callback sees the data already saved to the cache', () async {
      final loc = _ca('Toronto, ON');
      final cache = await _cacheWith([loc]);
      int? forecastLenInCache;

      await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [loc],
        onUpdated: (u) async {
          forecastLenInCache =
              _byName(cache)[u.displayName]!.cachedForecast.length;
        },
      );

      expect(forecastLenInCache, 3);
    });

    test('onUpdated is optional', () async {
      final loc = _ca('Toronto, ON');
      final cache = await _cacheWith([loc]);
      final failed = await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: [loc],
      );
      expect(failed, isFalse);
    });

    test('a callback that throws counts as a failure but later locations still run',
        () async {
      // CONTRACT QUESTION: not specified. Pins current behaviour: the callback
      // runs inside the per-location try, so a throw marks the sync failed
      // while the data is already saved and the loop continues.
      final locs = [_ca('Toronto, ON'), _us('Bishop, CA')];
      final cache = await _cacheWith(locs);

      final failed = await syncPinnedLocations(
        refresher: _refresher(fakeNws(), fakeOpenMeteo()),
        cacheService: cache,
        locations: locs,
        onUpdated: (u) async {
          if (u.displayName == 'Toronto, ON') throw StateError('notify failed');
        },
      );

      expect(failed, isTrue);
      final saved = _byName(cache);
      expect(saved['Toronto, ON']!.cachedForecast, hasLength(3));
      expect(saved['Bishop, CA']!.cachedForecast, isNotEmpty);
    });
  });
}
