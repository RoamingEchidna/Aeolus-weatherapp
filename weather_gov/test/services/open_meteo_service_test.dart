import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:weather_gov/models/hourly_period.dart';
import 'package:weather_gov/services/nws_service.dart';
import 'package:weather_gov/services/open_meteo_service.dart';

// ---------------------------------------------------------------------------
// Fixture helpers
// ---------------------------------------------------------------------------

/// 2026-11-28-ish, the first hour of the contract example.
const int _t0 = 1795842000;

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

/// Builds an `hourly` object with [n] hours. Every array has [n] entries.
/// Defaults are boring values; [overrides] replaces whole arrays by key.
Map<String, dynamic> _hourly(
  int n, [
  Map<String, List<Object?>> overrides = const {},
]) {
  List<Object?> fill(Object? v) => List<Object?>.filled(n, v);
  final m = <String, List<Object?>>{
    'time': List<Object?>.generate(n, (i) => _t0 + i * 3600),
    'temperature_2m': fill(50.0),
    'relative_humidity_2m': fill(60),
    'dew_point_2m': fill(40.0),
    'precipitation_probability': fill(10),
    'rain': fill(0.0),
    'snowfall': fill(0.0),
    'wind_speed_10m': fill(5.0),
    'wind_direction_10m': fill(180),
    'weather_code': fill(0),
  };
  m.addAll(overrides);
  return m;
}

/// Full response body. [hourly] is omitted when null. [top] overrides or adds
/// top-level keys (a null value is written as JSON null). [remove] deletes
/// top-level keys.
String _response(
  Object? hourly, {
  Map<String, Object?> top = const {},
  List<String> remove = const [],
}) {
  final m = <String, Object?>{
    'latitude': 43.656162,
    'longitude': -79.39542,
    'utc_offset_seconds': -18000,
    'timezone': 'America/Toronto',
    'timezone_abbreviation': 'GMT-5',
    'hourly_units': {
      'time': 'unixtime',
      'temperature_2m': '°F',
      'relative_humidity_2m': '%',
      'dew_point_2m': '°F',
      'precipitation_probability': '%',
      'rain': 'inch',
      'snowfall': 'inch',
      'wind_speed_10m': 'mp/h',
      'wind_direction_10m': '°',
      'weather_code': 'wmo code',
    },
  };
  if (hourly != null) m['hourly'] = hourly;
  m.addAll(top);
  for (final k in remove) {
    m.remove(k);
  }
  return jsonEncode(m);
}

http.Client _clientFor(String body, {int status = 200}) =>
    MockClient((_) async => http.Response(body, status, headers: _jsonHeaders));

Future<NwsForecastResult> _fetch(String body, {int status = 200}) =>
    OpenMeteoService(client: _clientFor(body, status: status))
        .fetchForecast(43.65, -79.38);

/// Fetches a single hour built from [overrides] and returns that period.
Future<HourlyPeriod> _fetchOne(Map<String, List<Object?>> overrides) async {
  final result = await _fetch(_response(_hourly(1, overrides)));
  expect(result.periods, hasLength(1));
  return result.periods.single;
}

class _Code {
  final int code;
  final String text;
  final Map<String, String> types;
  const _Code(this.code, this.text, this.types);
}

const _codeTable = <_Code>[
  _Code(0, 'Clear', {}),
  _Code(1, 'Mostly Clear', {}),
  _Code(2, 'Partly Cloudy', {}),
  _Code(3, 'Overcast', {}),
  _Code(45, 'Fog', {'fog': 'definite'}),
  _Code(48, 'Freezing Fog', {'freezing_fog': 'definite'}),
  _Code(51, 'Light Drizzle', {'rain': 'chance'}),
  _Code(53, 'Drizzle', {'rain': 'likely'}),
  _Code(55, 'Heavy Drizzle', {'rain': 'definite'}),
  _Code(56, 'Light Freezing Drizzle', {'freezing_drizzle': 'chance'}),
  _Code(57, 'Freezing Drizzle', {'freezing_drizzle': 'likely'}),
  _Code(61, 'Light Rain', {'rain': 'chance'}),
  _Code(63, 'Rain', {'rain': 'likely'}),
  _Code(65, 'Heavy Rain', {'rain': 'definite'}),
  _Code(66, 'Light Freezing Rain', {'freezing_rain': 'chance'}),
  _Code(67, 'Freezing Rain', {'freezing_rain': 'likely'}),
  _Code(71, 'Light Snow', {'snow': 'chance'}),
  _Code(73, 'Snow', {'snow': 'likely'}),
  _Code(75, 'Heavy Snow', {'snow': 'definite'}),
  _Code(77, 'Snow Grains', {'snow': 'chance'}),
  _Code(80, 'Light Rain Showers', {'rain_showers': 'chance'}),
  _Code(81, 'Rain Showers', {'rain_showers': 'likely'}),
  _Code(82, 'Heavy Rain Showers', {'rain_showers': 'definite'}),
  _Code(85, 'Light Snow Showers', {'snow_showers': 'chance'}),
  _Code(86, 'Snow Showers', {'snow_showers': 'likely'}),
  _Code(95, 'Thunderstorms', {'thunderstorms': 'likely'}),
  _Code(96, 'Thunderstorms With Hail', {'thunderstorms': 'definite'}),
  _Code(99, 'Thunderstorms With Hail', {'thunderstorms': 'definite'}),
];

const _compass = [
  'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
  'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
];

void main() {
  group('OpenMeteoService request', () {
    test('sends one GET to the exact endpoint with exactly the documented query parameters and a User-Agent',
        () async {
      final requests = <http.BaseRequest>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(_response(_hourly(1)), 200, headers: _jsonHeaders);
      });

      await OpenMeteoService(client: client).fetchForecast(43.65, -79.38);

      expect(requests, hasLength(1));
      final r = requests.single;
      expect(r.method, 'GET');
      expect(r.url.scheme, 'https');
      expect(r.url.host, 'api.open-meteo.com');
      expect(r.url.path, '/v1/forecast');
      // CONTRACT QUESTION: "the arguments, as given" - assumed to mean the
      // plain Dart double toString (43.65 -> '43.65'). Trailing-zero values
      // such as 45.0 are not tested because the format is unspecified.
      expect(r.url.queryParameters, {
        'latitude': '43.65',
        'longitude': '-79.38',
        'hourly':
            'temperature_2m,relative_humidity_2m,dew_point_2m,precipitation_probability,rain,snowfall,wind_speed_10m,wind_direction_10m,weather_code',
        'models': 'gem_seamless',
        'forecast_days': '7',
        'timezone': 'auto',
        'timeformat': 'unixtime',
        'temperature_unit': 'fahrenheit',
        'wind_speed_unit': 'mph',
        'precipitation_unit': 'inch',
      });
      expect(r.headers['User-Agent'], 'WeatherGovApp/1.0');
    });

    test('does not send an API key or Authorization header', () async {
      late http.BaseRequest seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response(_response(_hourly(1)), 200, headers: _jsonHeaders);
      });
      await OpenMeteoService(client: client).fetchForecast(43.65, -79.38);
      expect(seen.url.queryParameters.containsKey('apikey'), isFalse);
      expect(seen.headers.containsKey('Authorization'), isFalse);
    });
  });

  group('OpenMeteoService happy path', () {
    test('maps the contract example plus a designed fourth hour field by field',
        () async {
      final hourly = {
        'time': [_t0, _t0 + 3600, _t0 + 7200, _t0 + 10800],
        'temperature_2m': [39.6, 40.7, 38.2, 30.4],
        'relative_humidity_2m': [85, 82, 86, 95],
        'dew_point_2m': [35.5, 35.6, 34.4, 29.1],
        'precipitation_probability': [7, 0, 0, 80],
        'rain': [0.0, 0.0, 0.0, 0.0],
        'snowfall': [0.0, 0.0, 0.0, 0.12],
        'wind_speed_10m': [2.2, 1.6, 2.5, 12.5],
        'wind_direction_10m': [272, 245, 273, 10],
        'weather_code': [3, 0, 3, 73],
      };
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response(_response(hourly), 200, headers: _jsonHeaders);
      });

      final result =
          await OpenMeteoService(client: client).fetchForecast(43.65, -79.38);

      expect(calls, 1);
      expect(result.locationName, '');
      expect(result.alerts, isEmpty);
      expect(result.tzOffsetHours, -5);
      expect(result.timeZone, 'America/Toronto');
      expect(result.periods, hasLength(4));

      final p0 = result.periods[0];
      expect(p0.startTime,
          DateTime.fromMillisecondsSinceEpoch(_t0 * 1000, isUtc: true));
      expect(p0.temperature, 40); // 39.6
      expect(p0.precipChance, 7);
      expect(p0.relativeHumidity, 85);
      expect(p0.dewpointF, 35.5);
      expect(p0.windSpeedMph, 2.2);
      expect(p0.windDirection, 'W'); // 272
      expect(p0.shortForecast, 'Overcast');
      expect(p0.iconUrl, '');
      expect(p0.rainInches, 0.0);
      expect(p0.snowInches, 0.0);
      expect(p0.thunderPct, isNull);
      expect(p0.weatherTypes, <String, String>{});

      final p1 = result.periods[1];
      expect(p1.startTime,
          DateTime.fromMillisecondsSinceEpoch((_t0 + 3600) * 1000, isUtc: true));
      expect(p1.temperature, 41); // 40.7
      expect(p1.precipChance, 0);
      expect(p1.relativeHumidity, 82);
      expect(p1.dewpointF, 35.6);
      expect(p1.windSpeedMph, 1.6);
      expect(p1.windDirection, 'WSW'); // 245
      expect(p1.shortForecast, 'Clear');
      expect(p1.weatherTypes, <String, String>{});

      final p2 = result.periods[2];
      expect(p2.temperature, 38); // 38.2
      expect(p2.relativeHumidity, 86);
      expect(p2.dewpointF, 34.4);
      expect(p2.windSpeedMph, 2.5);
      expect(p2.windDirection, 'W'); // 273
      expect(p2.shortForecast, 'Overcast');

      final p3 = result.periods[3];
      expect(p3.startTime,
          DateTime.fromMillisecondsSinceEpoch((_t0 + 10800) * 1000, isUtc: true));
      expect(p3.temperature, 30); // 30.4
      expect(p3.precipChance, 80);
      expect(p3.relativeHumidity, 95);
      expect(p3.dewpointF, 29.1);
      expect(p3.windSpeedMph, 12.5);
      expect(p3.windDirection, 'N'); // 10
      expect(p3.shortForecast, 'Snow');
      expect(p3.iconUrl, '');
      expect(p3.rainInches, 0.0);
      expect(p3.snowInches, 0.12);
      expect(p3.thunderPct, isNull);
      expect(p3.weatherTypes, {'snow': 'likely'});
    });

    test('passes positive rain amounts through unchanged', () async {
      final p = await _fetchOne({
        'rain': [0.35],
        'weather_code': [63],
      });
      expect(p.rainInches, 0.35);
      expect(p.snowInches, 0.0);
    });

    test('periods stay in the response time order', () async {
      final result = await _fetch(_response(_hourly(6)));
      final times = result.periods.map((p) => p.startTime).toList();
      expect(times, hasLength(6));
      for (var i = 0; i < times.length; i++) {
        expect(times[i],
            DateTime.fromMillisecondsSinceEpoch((_t0 + i * 3600) * 1000, isUtc: true));
      }
    });

    test('startTime is a UTC DateTime', () async {
      final p = await _fetchOne({});
      expect(p.startTime.isUtc, isTrue);
    });

    test('a full 168-hour response yields 168 periods', () async {
      final result = await _fetch(_response(_hourly(168)));
      expect(result.periods, hasLength(168));
    });

    test('thunderPct is always null, even for thunderstorm codes', () async {
      for (final code in [95, 96, 99]) {
        final p = await _fetchOne({'weather_code': [code]});
        expect(p.thunderPct, isNull, reason: 'code $code');
      }
    });

    test('iconUrl is empty and locationName is empty and alerts are empty',
        () async {
      final result = await _fetch(_response(_hourly(2)));
      expect(result.locationName, '');
      expect(result.alerts, isEmpty);
      for (final p in result.periods) {
        expect(p.iconUrl, '');
      }
    });

    test('integer JSON numbers are accepted for double fields', () async {
      final p = await _fetchOne({
        'temperature_2m': [40],
        'dew_point_2m': [35],
        'wind_speed_10m': [7],
        'rain': [1],
        'snowfall': [2],
      });
      expect(p.temperature, 40);
      expect(p.dewpointF, 35.0);
      expect(p.windSpeedMph, 7.0);
      expect(p.rainInches, 1.0);
      expect(p.snowInches, 2.0);
    });

    test('temperature is rounded to the nearest int', () async {
      final temps = [39.4, 39.5, 39.6, -4.4, -4.6, 0.2, 40];
      final expected = [39, 40, 40, -4, -5, 0, 40];
      final result = await _fetch(
          _response(_hourly(temps.length, {'temperature_2m': temps})));
      expect(result.periods.map((p) => p.temperature).toList(), expected);
    });
  });

  group('OpenMeteoService timezone', () {
    Future<NwsForecastResult> withTop(Map<String, Object?> top,
            {List<String> remove = const []}) =>
        _fetch(_response(_hourly(1), top: top, remove: remove));

    test('-18000 s (EST) -> -5', () async {
      expect((await withTop({'utc_offset_seconds': -18000})).tzOffsetHours, -5);
    });

    test('-14400 s (EDT) -> -4', () async {
      expect((await withTop({'utc_offset_seconds': -14400})).tzOffsetHours, -4);
    });

    test('0 s -> 0', () async {
      expect((await withTop({'utc_offset_seconds': 0})).tzOffsetHours, 0);
    });

    test('whole positive offset 3600 s -> 1', () async {
      expect((await withTop({'utc_offset_seconds': 3600})).tzOffsetHours, 1);
    });

    test('half-hour zone 19800 s (India, 5.5) rounds to 6', () async {
      expect((await withTop({'utc_offset_seconds': 19800})).tzOffsetHours, 6);
    });

    test('half-hour zone -12600 s (Newfoundland, -3.5) rounds to -4 (.round() away from zero)',
        () async {
      // Contract says ".round()", which in Dart rounds halves away from zero.
      expect((await withTop({'utc_offset_seconds': -12600})).tzOffsetHours, -4);
    });

    test('45-minute zone 20700 s (Nepal, 5.75) rounds to 6', () async {
      expect((await withTop({'utc_offset_seconds': 20700})).tzOffsetHours, 6);
    });

    test('quarter-hour just under half rounds down: 5.25 h -> 5', () async {
      expect((await withTop({'utc_offset_seconds': 18900})).tzOffsetHours, 5);
    });

    test('timeZone is the response timezone string', () async {
      final r = await withTop({'timezone': 'America/Vancouver'});
      expect(r.timeZone, 'America/Vancouver');
    });

    test('timeZone is empty string when timezone is absent', () async {
      final r = await withTop({}, remove: ['timezone']);
      expect(r.timeZone, '');
    });
  });

  group('OpenMeteoService wind direction', () {
    test('each of the 16 compass centres maps to its name', () async {
      final degs = [for (var i = 0; i < 16; i++) i * 22.5];
      final result = await _fetch(
          _response(_hourly(16, {'wind_direction_10m': degs})));
      for (var i = 0; i < 16; i++) {
        expect(result.periods[i].windDirection, _compass[i],
            reason: 'degrees ${degs[i]}');
      }
    });

    test('just inside each point\'s +/-11.25 band maps to that point', () async {
      final degs = <double>[];
      final names = <String>[];
      for (var i = 0; i < 16; i++) {
        degs.add(i * 22.5 + 11.2);
        names.add(_compass[i]);
        if (i > 0) {
          degs.add(i * 22.5 - 11.2);
          names.add(_compass[i]);
        }
      }
      final result = await _fetch(
          _response(_hourly(degs.length, {'wind_direction_10m': degs})));
      for (var i = 0; i < degs.length; i++) {
        expect(result.periods[i].windDirection, names[i],
            reason: 'degrees ${degs[i]}');
      }
    });

    test('N wraps: 0, 360, 359.9, 348.8, 11.2 all give N', () async {
      final degs = [0, 360, 359.9, 348.8, 11.2];
      final result = await _fetch(
          _response(_hourly(degs.length, {'wind_direction_10m': degs})));
      for (var i = 0; i < degs.length; i++) {
        expect(result.periods[i].windDirection, 'N',
            reason: 'degrees ${degs[i]}');
      }
    });

    test('just outside the N band: 11.3 -> NNE and 348.7 -> NNW', () async {
      // CONTRACT QUESTION: exact boundary values (11.25, 33.75, ..., 348.75)
      // are not specified (which side owns them), so they are not tested.
      final result = await _fetch(_response(
          _hourly(2, {'wind_direction_10m': [11.3, 348.7]})));
      expect(result.periods[0].windDirection, 'NNE');
      expect(result.periods[1].windDirection, 'NNW');
    });

    test('integer and decimal degree values both work', () async {
      final result = await _fetch(_response(
          _hourly(3, {'wind_direction_10m': [90, 90.0, 270]})));
      expect(result.periods.map((p) => p.windDirection).toList(),
          ['E', 'E', 'W']);
    });
  });

  group('OpenMeteoService weather_code table', () {
    for (final c in _codeTable) {
      test('code ${c.code} -> "${c.text}" with ${c.types}', () async {
        final p = await _fetchOne({'weather_code': [c.code]});
        expect(p.shortForecast, c.text);
        expect(p.weatherTypes, c.types);
      });
    }

    test('unknown codes give "Unknown" and an empty weatherTypes map', () async {
      // 4, 44, 100 and -1 are not in the table.
      for (final code in [4, 44, 100, -1, 999]) {
        final p = await _fetchOne({'weather_code': [code]});
        expect(p.shortForecast, 'Unknown', reason: 'code $code');
        // CONTRACT QUESTION: contract says weatherTypes is "{} when no type
        // applies"; assumed that includes unknown/null codes (non-null map).
        expect(p.weatherTypes, <String, String>{}, reason: 'code $code');
      }
    });

    test('null code gives "Unknown" and an empty weatherTypes map', () async {
      final p = await _fetchOne({'weather_code': [null]});
      expect(p.shortForecast, 'Unknown');
      expect(p.weatherTypes, <String, String>{});
    });
  });

  group('OpenMeteoService null handling', () {
    test('an hour with null temperature is skipped; others keep their order',
        () async {
      final result = await _fetch(_response(_hourly(4, {
        'temperature_2m': [40.0, null, 42.0, 43.0],
      })));
      expect(result.periods, hasLength(3));
      expect(result.periods.map((p) => p.temperature).toList(), [40, 42, 43]);
      expect(
        result.periods.map((p) => p.startTime.millisecondsSinceEpoch ~/ 1000).toList(),
        [_t0, _t0 + 7200, _t0 + 10800],
      );
    });

    test('null temperature in the first and last hours is skipped too', () async {
      final result = await _fetch(_response(_hourly(3, {
        'temperature_2m': [null, 41.0, null],
      })));
      expect(result.periods, hasLength(1));
      expect(result.periods.single.temperature, 41);
      expect(result.periods.single.startTime.millisecondsSinceEpoch ~/ 1000,
          _t0 + 3600);
    });

    test('nulls in other arrays fall back to their defaults', () async {
      final p = await _fetchOne({
        'precipitation_probability': [null],
        'relative_humidity_2m': [null],
        'dew_point_2m': [null],
        'wind_speed_10m': [null],
        'wind_direction_10m': [null],
        'weather_code': [null],
        'rain': [null],
        'snowfall': [null],
      });
      expect(p.precipChance, 0);
      expect(p.relativeHumidity, 0);
      expect(p.dewpointF, 0.0);
      expect(p.windSpeedMph, 0.0);
      expect(p.windDirection, '');
      expect(p.shortForecast, 'Unknown');
      expect(p.rainInches, isNull);
      expect(p.snowInches, isNull);
      expect(p.thunderPct, isNull);
    });

    test('each non-temperature null only affects its own field', () async {
      // Two hours; hour 0 has all-null extras, hour 1 is normal and must be
      // untouched.
      final result = await _fetch(_response(_hourly(2, {
        'precipitation_probability': [null, 30],
        'relative_humidity_2m': [null, 70],
        'dew_point_2m': [null, 33.3],
        'wind_speed_10m': [null, 9.5],
        'wind_direction_10m': [null, 90],
        'weather_code': [null, 61],
        'rain': [null, 0.05],
        'snowfall': [null, 0.0],
      })));
      expect(result.periods, hasLength(2));
      final p1 = result.periods[1];
      expect(p1.precipChance, 30);
      expect(p1.relativeHumidity, 70);
      expect(p1.dewpointF, 33.3);
      expect(p1.windSpeedMph, 9.5);
      expect(p1.windDirection, 'E');
      expect(p1.shortForecast, 'Light Rain');
      expect(p1.rainInches, 0.05);
      expect(p1.snowInches, 0.0);
    });

    test('zero usable hours (all temperatures null) returns empty periods, not an exception',
        () async {
      final result = await _fetch(_response(_hourly(3, {
        'temperature_2m': [null, null, null],
      })));
      expect(result.periods, isEmpty);
      expect(result.alerts, isEmpty);
      expect(result.locationName, '');
      expect(result.tzOffsetHours, -5);
      expect(result.timeZone, 'America/Toronto');
    });

    test('empty hourly arrays return empty periods, not an exception', () async {
      final result = await _fetch(_response(_hourly(0)));
      expect(result.periods, isEmpty);
      expect(result.tzOffsetHours, -5);
    });
  });

  group('OpenMeteoService errors', () {
    test('non-200 (500) throws OpenMeteoException', () async {
      await expectLater(
        _fetch('server error', status: 500),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('non-200 (400 with JSON error body) throws OpenMeteoException',
        () async {
      await expectLater(
        _fetch('{"error":true,"reason":"bad latitude"}', status: 400),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('non-200 (404) throws OpenMeteoException even if the body is a valid forecast',
        () async {
      await expectLater(
        _fetch(_response(_hourly(1)), status: 404),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('429 throws OpenMeteoException whose message mentions the limit',
        () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{"error":true,"reason":"too many"}', 429,
            headers: _jsonHeaders);
      });
      await expectLater(
        OpenMeteoService(client: client).fetchForecast(43.65, -79.38),
        throwsA(isA<OpenMeteoException>().having(
            (e) => e.message.toLowerCase(), 'message', contains('limit'))),
      );
      expect(calls, 1, reason: 'no retry');
    });

    test('exception toString returns its message', () {
      const e = OpenMeteoException('boom');
      expect(e.message, 'boom');
      expect(e.toString(), 'boom');
      expect(e, isA<Exception>());
    });

    test('body that is not valid JSON throws OpenMeteoException', () async {
      await expectLater(
        _fetch('this is not json {'),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('empty body with status 200 throws OpenMeteoException', () async {
      await expectLater(
        _fetch(''),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('valid JSON without an hourly object throws OpenMeteoException',
        () async {
      await expectLater(
        _fetch(_response(null)),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('hourly present but JSON null throws OpenMeteoException', () async {
      await expectLater(
        _fetch(_response(null, top: {'hourly': null})),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('valid JSON that is not an object (a list) throws OpenMeteoException',
        () async {
      // CONTRACT QUESTION: contract only says "no hourly object"; a top-level
      // JSON array is read as falling under that.
      await expectLater(
        _fetch('[1,2,3]'),
        throwsA(isA<OpenMeteoException>()),
      );
    });

    test('network error propagates and is not swallowed', () async {
      // CONTRACT QUESTION: contract says network failure "propagates as an
      // exception"; read literally as the original exception type, unwrapped.
      final client = MockClient((_) async => throw http.ClientException('boom'));
      await expectLater(
        OpenMeteoService(client: client).fetchForecast(43.65, -79.38),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('network error is not turned into fake data (no result returned)',
        () async {
      final client = MockClient((_) async => throw http.ClientException('boom'));
      NwsForecastResult? result;
      try {
        result = await OpenMeteoService(client: client)
            .fetchForecast(43.65, -79.38);
      } catch (_) {}
      expect(result, isNull);
    });
  });

  group('OpenMeteoService edge cases pinned after review', () {
    test('any status other than 200 (201, 204, 302) throws OpenMeteoException',
        () async {
      for (final status in [201, 204, 302]) {
        await expectLater(
          _fetch(_response(_hourly(1)), status: status),
          throwsA(isA<OpenMeteoException>()),
          reason: 'status $status',
        );
      }
    });

    test('missing utc_offset_seconds gives tzOffsetHours 0', () async {
      final r = await _fetch(
          _response(_hourly(1), remove: ['utc_offset_seconds']));
      expect(r.tzOffsetHours, 0);
      expect(r.periods, hasLength(1));
    });

    test('an optional array missing entirely applies the defaults', () async {
      final hourly = _hourly(1)
        ..remove('dew_point_2m')
        ..remove('rain')
        ..remove('wind_direction_10m')
        ..remove('weather_code');
      final r = await _fetch(_response(hourly));
      final p = r.periods.single;
      expect(p.dewpointF, 0.0);
      expect(p.rainInches, isNull);
      expect(p.windDirection, '');
      expect(p.shortForecast, 'Unknown');
    });

    test('arrays shorter than time apply defaults for the missing hours',
        () async {
      final r = await _fetch(_response(_hourly(3, {
        'rain': [0.2],
        'weather_code': [61],
      })));
      expect(r.periods, hasLength(3));
      expect(r.periods[0].rainInches, 0.2);
      expect(r.periods[0].shortForecast, 'Light Rain');
      expect(r.periods[2].rainInches, isNull);
      expect(r.periods[2].shortForecast, 'Unknown');
    });

    test('a missing temperature array means no usable hours, not an exception',
        () async {
      final hourly = _hourly(3)..remove('temperature_2m');
      final r = await _fetch(_response(hourly));
      expect(r.periods, isEmpty);
    });

    test('weatherTypes maps are independent between periods', () async {
      final r = await _fetch(_response(_hourly(2, {
        'weather_code': [63, 63],
      })));
      expect(r.periods[0].weatherTypes, {'rain': 'likely'});
      expect(r.periods[1].weatherTypes, {'rain': 'likely'});
    });
  });

  group('OpenMeteoService timeout', () {
    test('times out instead of hanging forever when the request never responds',
        () {
      fakeAsync((async) {
        final client = MockClient((_) => Future.delayed(
              const Duration(minutes: 10),
              () => http.Response(_response(_hourly(1)), 200,
                  headers: _jsonHeaders),
            ));
        final service = OpenMeteoService(client: client);

        Object? capturedError;
        service.fetchForecast(43.65, -79.38).then(
              (_) {},
              onError: (Object e) {
                capturedError = e;
              },
            );

        async.elapse(const Duration(minutes: 2));

        expect(capturedError, isA<TimeoutException>());
      });
    });

    test('the timeout is one minute: nothing at 59 s, TimeoutException by 61 s',
        () {
      fakeAsync((async) {
        final client = MockClient((_) => Future.delayed(
              const Duration(minutes: 10),
              () => http.Response(_response(_hourly(1)), 200,
                  headers: _jsonHeaders),
            ));
        final service = OpenMeteoService(client: client);

        Object? capturedError;
        service.fetchForecast(43.65, -79.38).then(
              (_) {},
              onError: (Object e) {
                capturedError = e;
              },
            );

        async.elapse(const Duration(seconds: 59));
        expect(capturedError, isNull);

        async.elapse(const Duration(seconds: 2));
        expect(capturedError, isA<TimeoutException>());
      });
    });

    test('a response that arrives after 30 s (inside the limit) succeeds', () {
      fakeAsync((async) {
        final client = MockClient((_) => Future.delayed(
              const Duration(seconds: 30),
              () => http.Response(_response(_hourly(2)), 200,
                  headers: _jsonHeaders),
            ));
        final service = OpenMeteoService(client: client);

        NwsForecastResult? result;
        Object? capturedError;
        service.fetchForecast(43.65, -79.38).then(
              (r) => result = r,
              onError: (Object e) {
                capturedError = e;
              },
            );

        async.elapse(const Duration(seconds: 31));

        expect(capturedError, isNull);
        expect(result, isNotNull);
        expect(result!.periods, hasLength(2));
      });
    });
  });
}
