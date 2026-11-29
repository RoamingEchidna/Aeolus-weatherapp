import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/hourly_period.dart';
import 'nws_service.dart';

const _kRequestTimeout = Duration(minutes: 1);

class OpenMeteoException implements Exception {
  final String message;
  const OpenMeteoException(this.message);
  @override
  String toString() => message;
}

/// Hourly forecast from Open-Meteo's `gem_seamless` model (Environment
/// Canada's GEM models), shaped like [NwsService]'s result so the rest of the
/// app can use either. Free tier: non-commercial use, CC-BY 4.0 attribution
/// ("Weather data by Open-Meteo.com"). See
/// docs/superpowers/specs/2026-11-28-open-meteo-forecast-service.md.
class OpenMeteoService {
  final http.Client _client;
  static const _host = 'api.open-meteo.com';
  static const _path = '/v1/forecast';
  static const _headers = {'User-Agent': 'WeatherGovApp/1.0'};

  OpenMeteoService({http.Client? client}) : _client = client ?? http.Client();

  Future<NwsForecastResult> fetchForecast(double lat, double lon) async {
    final uri = Uri.https(_host, _path, {
      'latitude': lat.toString(),
      'longitude': lon.toString(),
      'hourly': 'temperature_2m,relative_humidity_2m,dew_point_2m,'
          'precipitation_probability,rain,snowfall,wind_speed_10m,'
          'wind_direction_10m,weather_code',
      'models': 'gem_seamless',
      'forecast_days': '7',
      'timezone': 'auto',
      'timeformat': 'unixtime',
      'temperature_unit': 'fahrenheit',
      'wind_speed_unit': 'mph',
      'precipitation_unit': 'inch',
    });

    final resp =
        await _client.get(uri, headers: _headers).timeout(_kRequestTimeout);
    if (resp.statusCode == 429) {
      throw const OpenMeteoException(
          'Open-Meteo request limit reached (HTTP 429). Try again later.');
    }
    if (resp.statusCode != 200) {
      throw OpenMeteoException(
          'Open-Meteo returned HTTP ${resp.statusCode}.');
    }

    final Object? body;
    try {
      body = json.decode(resp.body);
    } on FormatException {
      throw const OpenMeteoException('Open-Meteo sent an unreadable response.');
    }
    if (body is! Map<String, dynamic> || body['hourly'] is! Map) {
      throw const OpenMeteoException(
          'Open-Meteo response has no hourly forecast.');
    }
    final hourly = body['hourly'] as Map<String, dynamic>;

    List<dynamic> col(String key) {
      final v = hourly[key];
      return v is List ? v : const [];
    }

    final times = col('time');
    final temps = col('temperature_2m');
    final humidity = col('relative_humidity_2m');
    final dew = col('dew_point_2m');
    final pop = col('precipitation_probability');
    final rain = col('rain');
    final snow = col('snowfall');
    final windSpeed = col('wind_speed_10m');
    final windDir = col('wind_direction_10m');
    final codes = col('weather_code');

    num? at(List<dynamic> list, int i) {
      if (i >= list.length) return null;
      final v = list[i];
      return v is num ? v : null;
    }

    final periods = <HourlyPeriod>[];
    for (var i = 0; i < times.length; i++) {
      final t = at(times, i);
      final temp = at(temps, i);
      if (t == null || temp == null) continue; // model has no data this hour

      final code = at(codes, i)?.toInt();
      final deg = at(windDir, i);
      periods.add(HourlyPeriod(
        startTime:
            DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true),
        temperature: temp.round(),
        precipChance: at(pop, i)?.round() ?? 0,
        relativeHumidity: at(humidity, i)?.round() ?? 0,
        dewpointF: at(dew, i)?.toDouble() ?? 0.0,
        windSpeedMph: at(windSpeed, i)?.toDouble() ?? 0.0,
        windDirection: deg == null ? '' : _compass(deg.toDouble()),
        shortForecast: _codeText[code] ?? 'Unknown',
        iconUrl: '',
        rainInches: at(rain, i)?.toDouble(),
        snowInches: at(snow, i)?.toDouble(),
        thunderPct: null,
        weatherTypes: Map<String, String>.from(_codeTypes[code] ?? const {}),
      ));
    }

    final offsetSeconds = body['utc_offset_seconds'];
    return NwsForecastResult(
      locationName: '',
      periods: periods,
      alerts: const [],
      tzOffsetHours: offsetSeconds is num ? (offsetSeconds / 3600).round() : 0,
      timeZone: body['timezone'] is String ? body['timezone'] as String : '',
    );
  }

  static const _points = [
    'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
    'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
  ];

  /// 16-point compass name; each point covers +/-11.25 degrees around its
  /// centre.
  static String _compass(double degrees) {
    final d = ((degrees % 360) + 360) % 360;
    return _points[((d / 22.5) + 0.5).floor() % 16];
  }

  // WMO weather codes as used by Open-Meteo. The coverage words (chance,
  // likely, definite) are the ones the Precip Detail row understands.
  static const _codeText = <int, String>{
    0: 'Clear',
    1: 'Mostly Clear',
    2: 'Partly Cloudy',
    3: 'Overcast',
    45: 'Fog',
    48: 'Freezing Fog',
    51: 'Light Drizzle',
    53: 'Drizzle',
    55: 'Heavy Drizzle',
    56: 'Light Freezing Drizzle',
    57: 'Freezing Drizzle',
    61: 'Light Rain',
    63: 'Rain',
    65: 'Heavy Rain',
    66: 'Light Freezing Rain',
    67: 'Freezing Rain',
    71: 'Light Snow',
    73: 'Snow',
    75: 'Heavy Snow',
    77: 'Snow Grains',
    80: 'Light Rain Showers',
    81: 'Rain Showers',
    82: 'Heavy Rain Showers',
    85: 'Light Snow Showers',
    86: 'Snow Showers',
    95: 'Thunderstorms',
    96: 'Thunderstorms With Hail',
    99: 'Thunderstorms With Hail',
  };

  static const _codeTypes = <int, Map<String, String>>{
    45: {'fog': 'definite'},
    48: {'freezing_fog': 'definite'},
    51: {'rain': 'chance'},
    53: {'rain': 'likely'},
    55: {'rain': 'definite'},
    56: {'freezing_drizzle': 'chance'},
    57: {'freezing_drizzle': 'likely'},
    61: {'rain': 'chance'},
    63: {'rain': 'likely'},
    65: {'rain': 'definite'},
    66: {'freezing_rain': 'chance'},
    67: {'freezing_rain': 'likely'},
    71: {'snow': 'chance'},
    73: {'snow': 'likely'},
    75: {'snow': 'definite'},
    77: {'snow': 'chance'},
    80: {'rain_showers': 'chance'},
    81: {'rain_showers': 'likely'},
    82: {'rain_showers': 'definite'},
    85: {'snow_showers': 'chance'},
    86: {'snow_showers': 'likely'},
    95: {'thunderstorms': 'likely'},
    96: {'thunderstorms': 'definite'},
    99: {'thunderstorms': 'definite'},
  };
}
