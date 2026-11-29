import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:weather_gov/services/nominatim_service.dart';

import '../helpers/canada_fakes.dart';

/// One Photon feature.
Map<String, dynamic> _feature(
  String name,
  String? state,
  String? countrycode, {
  double lat = 45.0,
  double lon = -75.0,
}) =>
    {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [lon, lat],
      },
      'properties': {
        if (name.isNotEmpty) 'name': name,
        if (state != null) 'state': state,
        if (countrycode != null) 'countrycode': countrycode,
      },
    };

String _photon(List<Map<String, dynamic>> features) =>
    jsonEncode({'type': 'FeatureCollection', 'features': features});

FakeHttp _photonClient(List<Map<String, dynamic>> features) =>
    FakeHttp((_) async => http.Response(_photon(features), 200));

Future<List<SuggestionResult>> _suggest(
        List<Map<String, dynamic>> features, String query) =>
    NominatimService(client: _photonClient(features)).suggest(query);

void main() {
  group('Result classes', () {
    test('SuggestionResult.countryCode defaults to US and can be CA', () {
      const us = SuggestionResult(
          displayName: 'a', shortName: 'a', lat: 1, lon: 2);
      const ca = SuggestionResult(
          displayName: 'a', shortName: 'a', lat: 1, lon: 2, countryCode: 'CA');
      expect(us.countryCode, 'US');
      expect(ca.countryCode, 'CA');
    });

    test('GeocodingResult.countryCode defaults to US and can be CA', () {
      const us = GeocodingResult(displayName: 'a', lat: 1, lon: 2);
      const ca = GeocodingResult(
          displayName: 'a', lat: 1, lon: 2, countryCode: 'CA');
      expect(us.countryCode, 'US');
      expect(ca.countryCode, 'CA');
    });
  });

  group('NominatimService.suggest request', () {
    test('uses the US+Canada bbox and keeps every other parameter', () async {
      final client = _photonClient([]);
      await NominatimService(client: client).suggest('Tor');

      expect(client.requests, hasLength(1));
      final u = client.requests.single;
      expect(u.host, 'photon.komoot.io');
      expect(u.path, '/api/');
      expect(u.queryParameters, {
        'q': 'Tor',
        'limit': '15',
        'lang': 'en',
        'layer': 'city',
        'bbox': '-180,18,-52,84',
      });
    });
  });

  group('NominatimService.suggest country filter', () {
    test('keeps US and CA results, drops every other country', () async {
      final r = await _suggest([
        _feature('Toronto', 'Ontario', 'CA'),
        _feature('Toronto', 'Ohio', 'US'),
        _feature('Toronto', 'Sonora', 'MX'),
        _feature('Toronto', 'Qaasuitsup', 'GL'),
        _feature('Toronto', 'Siberia', 'RU'),
        _feature('Toronto', 'Somewhere', null), // no countrycode at all
      ], 'Tor');

      expect(r.map((s) => s.shortName).toList(), ['Toronto, ON', 'Toronto, OH']);
      expect(r.map((s) => s.countryCode).toList(), ['CA', 'US']);
    });

    test('a result list with only foreign countries gives no suggestions',
        () async {
      final r = await _suggest([
        _feature('Tulum', 'Quintana Roo', 'MX'),
        _feature('Tver', 'Tver Oblast', 'RU'),
      ], 'Tu');
      expect(r, isEmpty);
    });

    test('lat/lon come from the Photon coordinates (lon first)', () async {
      final r = await _suggest(
          [_feature('Calgary', 'Alberta', 'CA', lat: 51.05, lon: -114.07)],
          'Cal');
      expect(r.single.lat, 51.05);
      expect(r.single.lon, -114.07);
      expect(r.single.countryCode, 'CA');
    });
  });

  group('NominatimService.suggest province abbreviations', () {
    const table = {
      'Alberta': 'AB',
      'British Columbia': 'BC',
      'Manitoba': 'MB',
      'New Brunswick': 'NB',
      'Newfoundland and Labrador': 'NL',
      'Northwest Territories': 'NT',
      'Nova Scotia': 'NS',
      'Nunavut': 'NU',
      'Ontario': 'ON',
      'Prince Edward Island': 'PE',
      'Quebec': 'QC',
      'Québec': 'QC',
      'Saskatchewan': 'SK',
      'Yukon': 'YT',
    };
    for (final e in table.entries) {
      test('${e.key} -> ${e.value}', () async {
        final r = await _suggest([_feature('Zedville', e.key, 'CA')], 'Zed');
        expect(r, hasLength(1));
        expect(r.single.shortName, 'Zedville, ${e.value}');
        expect(r.single.displayName, 'Zedville, ${e.value}');
        expect(r.single.countryCode, 'CA');
      });
    }

    test('a province not in the table uses the full string', () async {
      final r = await _suggest(
          [_feature('Zedville', 'Atlantis Province', 'CA')], 'Zed');
      expect(r.single.shortName, 'Zedville, Atlantis Province');
    });

    test('US states still abbreviate and are tagged US', () async {
      final r = await _suggest([_feature('Bishop', 'California', 'US')], 'Bis');
      expect(r.single.shortName, 'Bishop, CA');
      expect(r.single.countryCode, 'US');
    });

    test('US results use the US table, not the Canadian one', () async {
      // Not a real place: a US result whose state is a Canadian province name
      // must not be abbreviated.
      final r = await _suggest([_feature('Zedville', 'Ontario', 'US')], 'Zed');
      expect(r.single.shortName, 'Zedville, Ontario');
      expect(r.single.countryCode, 'US');
    });

    test('Canadian results use the Canadian table, not the US one', () async {
      final r =
          await _suggest([_feature('Zedville', 'California', 'CA')], 'Zed');
      expect(r.single.shortName, 'Zedville, California');
      expect(r.single.countryCode, 'CA');
    });
  });

  group('NominatimService.suggest shared rules apply to Canada', () {
    test('Canadian result without a state is dropped', () async {
      final r = await _suggest([
        _feature('Zedville', null, 'CA'),
        _feature('Zedton', 'Ontario', 'CA'),
      ], 'Zed');
      expect(r.map((s) => s.shortName).toList(), ['Zedton, ON']);
    });

    test('Canadian result with an empty state is dropped', () async {
      final r = await _suggest([_feature('Zedville', '', 'CA')], 'Zed');
      expect(r, isEmpty);
    });

    test('Canadian result without a name is dropped', () async {
      final r = await _suggest([
        _feature('', 'Ontario', 'CA'),
        _feature('Zedton', 'Ontario', 'CA'),
      ], 'Zed');
      expect(r.map((s) => s.shortName).toList(), ['Zedton, ON']);
    });

    test('name must start with the query city part, case-insensitively',
        () async {
      final r = await _suggest([
        _feature('Port Toronto', 'Ontario', 'CA'), // contains, not prefix
        _feature('TORONTO', 'Ontario', 'CA'),
        _feature('Toronto Islands', 'Ontario', 'CA'),
      ], 'toro');
      expect(r.map((s) => s.shortName).toList(),
          ['TORONTO, ON', 'Toronto Islands, ON']);
    });

    test('query with a comma matches on the city part only', () async {
      final r = await _suggest(
          [_feature('Toronto', 'Ontario', 'CA')], 'Toronto, Ontario');
      expect(r.single.shortName, 'Toronto, ON');
    });

    test('duplicates by short name are removed (first wins)', () async {
      final r = await _suggest([
        _feature('Zedville', 'Ontario', 'CA', lat: 1.0, lon: 2.0),
        _feature('Zedville', 'Ontario', 'CA', lat: 3.0, lon: 4.0),
      ], 'Zed');
      expect(r, hasLength(1));
      expect(r.single.lat, 1.0);
    });

    test('same name in different countries is not a duplicate', () async {
      final r = await _suggest([
        _feature('London', 'Ontario', 'CA'),
        _feature('London', 'Kentucky', 'US'),
      ], 'Lon');
      expect(r.map((s) => s.shortName).toList(), ['London, ON', 'London, KY']);
    });

    test('at most 5 results, across both countries', () async {
      final r = await _suggest([
        for (var i = 0; i < 4; i++) _feature('Zed$i', 'Ontario', 'CA'),
        for (var i = 4; i < 8; i++) _feature('Zed$i', 'Ohio', 'US'),
      ], 'Zed');
      expect(r, hasLength(5));
      expect(r.map((s) => s.countryCode).toList(),
          ['CA', 'CA', 'CA', 'CA', 'US']);
    });

    test('a query shorter than 2 characters makes no request', () async {
      final client = _photonClient([_feature('Zed', 'Ontario', 'CA')]);
      final r = await NominatimService(client: client).suggest('Z');
      expect(r, isEmpty);
      expect(client.calls, 0);
    });
  });

  group('NominatimService.search', () {
    String body({
      String type = 'city',
      Map<String, dynamic>? address,
      bool omitAddress = false,
    }) =>
        jsonEncode([
          {
            'display_name': 'Toronto, Ontario, Canada',
            'lat': '43.65',
            'lon': '-79.38',
            'type': type,
            if (!omitAddress) 'address': address ?? {'postcode': 'M5H'},
          }
        ]);

    test('requests countrycodes us,ca and keeps the other parameters',
        () async {
      final client = fakeNominatim(body());
      await NominatimService(client: client).search('Toronto');

      final search = client.requests.firstWhere((u) => u.path == '/search');
      expect(search.host, 'nominatim.openstreetmap.org');
      expect(search.queryParameters, {
        'q': 'Toronto',
        'format': 'json',
        'limit': '5',
        'addressdetails': '1',
        'countrycodes': 'us,ca',
      });
    });

    test('lower-case ca in the address gives countryCode CA', () async {
      final r = await NominatimService(
              client: fakeNominatim(body(address: {
        'country_code': 'ca',
        'postcode': 'M5H',
      })))
          .search('Toronto');
      expect(r!.countryCode, 'CA');
      expect(r.displayName, 'Toronto, Ontario, Canada');
      expect(r.postcode, 'M5H');
    });

    test('lower-case us in the address gives countryCode US', () async {
      final r = await NominatimService(
              client: fakeNominatim(body(address: {
        'country_code': 'us',
        'postcode': '93514',
      })))
          .search('Bishop');
      expect(r!.countryCode, 'US');
    });

    test('missing address gives US', () async {
      final r = await NominatimService(
              client: fakeNominatim(body(omitAddress: true)))
          .search('Toronto');
      expect(r!.countryCode, 'US');
    });

    test('address without country_code gives US', () async {
      final r = await NominatimService(client: fakeNominatim(body()))
          .search('Toronto');
      expect(r!.countryCode, 'US');
    });

    test('the country comes from the result that was chosen (city preferred)',
        () async {
      // CONTRACT QUESTION: contract says "the result's countryCode"; read as
      // the same result the service already picks (first city/town/village).
      final client = fakeNominatim(jsonEncode([
        {
          'display_name': 'Ontario Region, USA',
          'lat': '40.0',
          'lon': '-100.0',
          'type': 'administrative',
          'address': {'country_code': 'us', 'postcode': '11111'},
        },
        {
          'display_name': 'Toronto, Ontario, Canada',
          'lat': '43.65',
          'lon': '-79.38',
          'type': 'city',
          'address': {'country_code': 'ca', 'postcode': 'M5H'},
        },
      ]));
      final r = await NominatimService(client: client).search('Toronto');
      expect(r!.displayName, 'Toronto, Ontario, Canada');
      expect(r.countryCode, 'CA');
    });
  });
}
