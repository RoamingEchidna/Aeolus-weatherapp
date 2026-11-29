import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/services/cache_service.dart';

import '../helpers/canada_fakes.dart';

SavedLocation _loc({String? countryCode, String name = 'Toronto, ON'}) {
  final base = SavedLocation(
    displayName: name,
    lat: 43.65,
    lon: -79.38,
    lastAccessed: DateTime.utc(2026, 4, 4),
    cachedForecast: [periodAt(DateTime.utc(2026, 4, 4, 21), temperature: 41)],
    cachedAlerts: const [],
    cacheTimestamp: DateTime.utc(2026, 4, 4, 12),
  );
  return countryCode == null ? base : base.copyWith(countryCode: countryCode);
}

void main() {
  group('SavedLocation.countryCode', () {
    test('defaults to US when not given', () {
      expect(_loc().countryCode, 'US');
    });

    test('constructor accepts CA', () {
      final l = SavedLocation(
        displayName: 'Toronto, ON',
        lat: 43.65,
        lon: -79.38,
        lastAccessed: DateTime.utc(2026, 4, 4),
        cachedForecast: const [],
        cachedAlerts: const [],
        cacheTimestamp: DateTime.utc(2026, 4, 4),
        countryCode: 'CA',
      );
      expect(l.countryCode, 'CA');
    });

    test('copyWith(countryCode:) changes it', () {
      expect(_loc().copyWith(countryCode: 'CA').countryCode, 'CA');
      expect(_loc(countryCode: 'CA').copyWith(countryCode: 'US').countryCode,
          'US');
    });

    test('copyWith without countryCode keeps it', () {
      final l = _loc(countryCode: 'CA').copyWith(displayName: 'Ottawa, ON');
      expect(l.countryCode, 'CA');
      expect(l.displayName, 'Ottawa, ON');
    });

    test('toJson always writes countryCode (US and CA)', () {
      expect(_loc().toJson()['countryCode'], 'US');
      expect(_loc(countryCode: 'CA').toJson()['countryCode'], 'CA');
    });

    test('toJson -> fromJson round trip keeps CA and the other fields', () {
      final restored =
          SavedLocation.fromJson(_loc(countryCode: 'CA').toJson());
      expect(restored.countryCode, 'CA');
      expect(restored.displayName, 'Toronto, ON');
      expect(restored.cachedForecast.single.temperature, 41);
    });

    test('toJson -> fromJson round trip keeps US', () {
      expect(SavedLocation.fromJson(_loc().toJson()).countryCode, 'US');
    });

    test('fromJson with the key missing (old saved data) gives US', () {
      final old = _loc(countryCode: 'CA').toJson()..remove('countryCode');
      expect(old.containsKey('countryCode'), isFalse);
      expect(SavedLocation.fromJson(old).countryCode, 'US');
    });

    test('fromJson with a non-string countryCode gives US', () {
      for (final bad in <Object?>[null, 5, true, ['CA'], {'a': 'CA'}]) {
        final j = _loc().toJson()..['countryCode'] = bad;
        expect(SavedLocation.fromJson(j).countryCode, 'US', reason: '$bad');
      }
    });

    test('fromJson of a CA json string is CA (guards a hard-coded US default)',
        () {
      final j = jsonDecode(jsonEncode(_loc(countryCode: 'CA').toJson()))
          as Map<String, dynamic>;
      expect(SavedLocation.fromJson(j).countryCode, 'CA');
    });
  });

  group('SavedLocation.countryCode through CacheService', () {
    test('saveAll then loadAll keeps CA and US', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheService(prefs);

      cache.saveAll([
        _loc(countryCode: 'CA', name: 'Toronto, ON'),
        _loc(name: 'Bishop, CA'),
      ]);
      final loaded = CacheService(prefs).loadAll();

      expect(loaded, hasLength(2));
      final byName = {for (final l in loaded) l.displayName: l};
      expect(byName['Toronto, ON']!.countryCode, 'CA');
      expect(byName['Bishop, CA']!.countryCode, 'US');
    });

    test('a list saved by an older app version (no countryCode) loads as US',
        () async {
      final oldJson = _loc().toJson()..remove('countryCode');
      SharedPreferences.setMockInitialValues({
        'saved_locations': jsonEncode([oldJson]),
      });
      final prefs = await SharedPreferences.getInstance();

      final loaded = CacheService(prefs).loadAll();

      expect(loaded, hasLength(1), reason: 'old entries must not be dropped');
      expect(loaded.single.countryCode, 'US');
    });

    test('addOrUpdate keeps the incoming countryCode', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheService(prefs);
      final updated = cache.addOrUpdate(
          [_loc(name: 'Toronto, ON')], _loc(countryCode: 'CA'));
      expect(updated.single.countryCode, 'CA');
    });
  });
}
