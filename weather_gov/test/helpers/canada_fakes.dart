// Shared fake HTTP clients for the Canada wiring tests.
//
// Every fake counts the requests it receives, so tests can prove that exactly
// one forecast service was used and the other was never touched.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gov/models/hourly_period.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/providers/forecast_provider.dart';
import 'package:weather_gov/services/cache_service.dart';
import 'package:weather_gov/services/nws_service.dart';
import 'package:weather_gov/services/open_meteo_service.dart';
import 'package:weather_gov/services/openuv_service.dart';

/// The merge rules compare against the real clock, so fake forecasts start at
/// the current UTC hour instead of a fixed date.
final DateTime forecastStart = DateTime.now()
    .toUtc()
    .copyWith(minute: 0, second: 0, millisecond: 0, microsecond: 0);

/// First-hour temperature (F) in the fake Open-Meteo forecast. Hours count up
/// from here: 30, 31, 32.
const int omTemp = 30;

/// Temperature (F) in the fake NWS forecast. Different from [omTemp] so a test
/// can tell which service the periods came from.
const int nwsTemp = 58;

/// An http client that records every request URL.
class FakeHttp extends http.BaseClient {
  FakeHttp(this._handler) {
    _inner = MockClient((req) async {
      requests.add(req.url);
      return _handler(req);
    });
  }

  final Future<http.Response> Function(http.Request) _handler;
  late final http.Client _inner;
  final List<Uri> requests = [];

  int get calls => requests.length;
  int callsWhere(bool Function(Uri) test) => requests.where(test).length;

  /// Number of NWS `/points/` lookups: one per NWS forecast fetch.
  int get nwsFetches => callsWhere((u) => u.path.contains('/points/'));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);
}

/// Fake Open-Meteo. [hours] hourly rows starting at [forecastStart].
/// Temperatures are [omTemp], [omTemp]+1, ... and the weather code is 3.
FakeHttp fakeOpenMeteo({
  bool fail = false,
  int status = 500,
  int hours = 3,
  int offsetSeconds = -18000,
  String timezone = 'America/Toronto',
}) {
  return FakeHttp((req) async {
    if (fail) return http.Response('error', status);
    final t0 = forecastStart.millisecondsSinceEpoch ~/ 1000;
    List<Object?> col(Object? Function(int i) f) =>
        [for (var i = 0; i < hours; i++) f(i)];
    return http.Response(
      jsonEncode({
        'utc_offset_seconds': offsetSeconds,
        'timezone': timezone,
        'hourly': {
          'time': col((i) => t0 + i * 3600),
          'temperature_2m': col((i) => omTemp + i.toDouble()),
          'relative_humidity_2m': col((_) => 60),
          'dew_point_2m': col((_) => 20.0),
          'precipitation_probability': col((_) => 10),
          'rain': col((_) => 0.0),
          'snowfall': col((_) => 0.0),
          'wind_speed_10m': col((_) => 5.0),
          'wind_direction_10m': col((_) => 180),
          'weather_code': col((_) => 3),
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

/// Fake NWS: one hourly period at [forecastStart] with temperature [nwsTemp].
FakeHttp fakeNws({bool fail = false}) {
  return FakeHttp((request) async {
    if (fail) return http.Response('error', 500);
    if (request.url.path.contains('/points/')) {
      return http.Response('''
        {"properties":{"gridId":"VEF","gridX":16,"gridY":169,
         "forecastHourly":"https://api.weather.gov/gridpoints/VEF/16,169/forecast/hourly",
         "forecastGridData":"https://api.weather.gov/gridpoints/VEF/16,169",
         "relativeLocation":{"properties":{"city":"Bishop","state":"CA"}},
         "timeZone":"America/Los_Angeles"}}
      ''', 200);
    }
    if (request.url.path.contains('/forecast/hourly')) {
      return http.Response('''
        {"properties":{"periods":[
          {"startTime":"${forecastStart.toIso8601String()}","temperature":$nwsTemp,
           "probabilityOfPrecipitation":{"unitCode":"wmoUnit:percent","value":0},
           "relativeHumidity":{"unitCode":"wmoUnit:percent","value":17},
           "dewpoint":{"unitCode":"wmoUnit:degC","value":-10.56},
           "windSpeed":"3 mph","windDirection":"S",
           "shortForecast":"Partly Cloudy",
           "icon":"https://api.weather.gov/icons/land/night/few?size=small"}
        ]}}
      ''', 200);
    }
    return http.Response('{"features":[]}', 200); // alerts / grid data
  });
}

/// Every UV request fails, so any UV in a result came from the cache.
FakeHttp fakeUv() => FakeHttp((_) async => http.Response('', 500));

/// Fake Nominatim `search` endpoint returning [body]; `/reverse` returns `{}`.
FakeHttp fakeNominatim(String body) => FakeHttp((req) async {
      if (req.url.path.contains('/reverse')) return http.Response('{}', 200);
      return http.Response(body, 200);
    });

HourlyPeriod periodAt(DateTime start, {int temperature = 50}) => HourlyPeriod(
      startTime: start,
      temperature: temperature,
      precipChance: 0,
      relativeHumidity: 20,
      dewpointF: 20,
      windSpeedMph: 3,
      windDirection: 'S',
      shortForecast: 'Clear',
      iconUrl: '',
    );

/// A saved location with an empty forecast and an old cache timestamp, so a
/// test can tell "refreshed" (forecast filled, timestamp new) from "untouched".
SavedLocation seededLocation(
  String name, {
  String countryCode = 'US',
  bool pinned = false,
  DateTime? lastAccessed,
  String? postcode,
  double lat = 40.0,
  double lon = -100.0,
}) =>
    SavedLocation(
      displayName: name,
      lat: lat,
      lon: lon,
      lastAccessed: lastAccessed ?? DateTime(2026, 1, 1),
      cachedForecast: const [],
      cachedAlerts: const [],
      cacheTimestamp: DateTime(2026, 1, 1),
      isPinned: pinned,
      postcode: postcode,
      countryCode: countryCode,
    );

/// A provider wired to counting fakes.
class Harness {
  Harness({
    required this.nws,
    required this.om,
    required this.nominatim,
    required this.prefs,
    required this.cache,
    required this.provider,
  });

  final FakeHttp nws;
  final FakeHttp om;
  final FakeHttp nominatim;
  final SharedPreferences prefs;
  final CacheService cache;
  final ForecastProvider provider;

  ForecastProvider newProviderOnSamePrefs() => ForecastProvider(
        nwsService: NwsService(client: nws),
        openMeteoService: OpenMeteoService(client: om),
        nominatimService: NominatimService(client: nominatim),
        cacheService: CacheService(prefs),
        openUvService: OpenUvService(client: fakeUv()),
        prefs: prefs,
      );
}

Future<Harness> makeHarness({
  FakeHttp? nws,
  FakeHttp? om,
  FakeHttp? nominatim,
  List<SavedLocation> seed = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final cache = CacheService(prefs);
  if (seed.isNotEmpty) cache.saveAll(seed);
  // Resolve each fake once so the Harness and the provider share the same
  // counting instance.
  final nwsFake = nws ?? fakeNws();
  final omFake = om ?? fakeOpenMeteo();
  final nominatimFake = nominatim ?? fakeNominatim('[]');
  return Harness(
    nws: nwsFake,
    om: omFake,
    nominatim: nominatimFake,
    prefs: prefs,
    cache: cache,
    provider: ForecastProvider(
      nwsService: NwsService(client: nwsFake),
      openMeteoService: OpenMeteoService(client: omFake),
      nominatimService: NominatimService(client: nominatimFake),
      cacheService: cache,
      openUvService: OpenUvService(client: fakeUv()),
      prefs: prefs,
    ),
  );
}
