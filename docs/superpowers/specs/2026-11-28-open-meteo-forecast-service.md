# Open-Meteo Forecast Service — Contract
_2026-11-28_

First step of Canada support (see `2026-07-26-canada-weather-support-design.md`, "Verification Findings"). ECCC's own hourly data is only 24 hours with few fields, so forecasts for Canadian locations come from **Open-Meteo** using its `gem_seamless` model (Environment Canada's GEM models). Alerts and radar stay with ECCC and are **out of scope here**.

## Scope

In scope: one new class, `OpenMeteoService`, in `weather_gov/lib/services/open_meteo_service.dart`. It fetches one location's forecast and returns the same result type `NwsService` returns, so the rest of the app can use it unchanged.

Out of scope (later steps): choosing NWS vs Open-Meteo per location, Canadian place search, the `countryCode` field, ECCC alerts, ECCC radar, the About-screen attribution.

## Interface

```dart
class OpenMeteoService {
  OpenMeteoService({http.Client? client});
  Future<NwsForecastResult> fetchForecast(double lat, double lon);
}

class OpenMeteoException implements Exception {
  final String message;
  const OpenMeteoException(this.message);
  @override
  String toString() => message;
}
```

`NwsForecastResult` and `HourlyPeriod` already exist (`lib/services/nws_service.dart`, `lib/models/hourly_period.dart`). `NwsService` is the style reference for client injection and timeouts.

## Request

`GET https://api.open-meteo.com/v1/forecast` with exactly these query parameters:

| Parameter | Value |
|---|---|
| `latitude`, `longitude` | the arguments, as given |
| `hourly` | `temperature_2m,relative_humidity_2m,dew_point_2m,precipitation_probability,rain,snowfall,wind_speed_10m,wind_direction_10m,weather_code` |
| `models` | `gem_seamless` |
| `forecast_days` | `7` |
| `timezone` | `auto` |
| `timeformat` | `unixtime` |
| `temperature_unit` | `fahrenheit` |
| `wind_speed_unit` | `mph` |
| `precipitation_unit` | `inch` |

- No API key. Send a `User-Agent` header (`WeatherGovApp/1.0`, same as `NwsService`).
- One request per call. Request timeout: 1 minute (same as the other services). A timeout must surface as an exception, not hang.

## Response shape (verified live, Toronto 43.65, -79.38)

```json
{
  "latitude": 43.656162, "longitude": -79.39542,
  "utc_offset_seconds": -18000,
  "timezone": "America/Toronto",
  "timezone_abbreviation": "GMT-5",
  "hourly_units": {"time": "unixtime", "temperature_2m": "°F", "relative_humidity_2m": "%",
    "dew_point_2m": "°F", "precipitation_probability": "%", "rain": "inch", "snowfall": "inch",
    "wind_speed_10m": "mp/h", "wind_direction_10m": "°", "weather_code": "wmo code"},
  "hourly": {
    "time": [1795842000, 1795845600, 1795849200],
    "temperature_2m": [39.6, 40.7, 38.2],
    "relative_humidity_2m": [85, 82, 86],
    "dew_point_2m": [35.5, 35.6, 34.4],
    "precipitation_probability": [7, 0, 0],
    "rain": [0.0, 0.0, 0.0],
    "snowfall": [0.0, 0.0, 0.0],
    "wind_speed_10m": [2.2, 1.6, 2.5],
    "wind_direction_10m": [272, 245, 273],
    "weather_code": [3, 0, 3]
  }
}
```

A real response has 168 entries (7 days × 24) in every array. All arrays are parallel (same index = same hour). `time` is Unix seconds (UTC).

## Output: `NwsForecastResult`

| Field | Rule |
|---|---|
| `locationName` | `''` (Open-Meteo has no place name; callers already have one) |
| `alerts` | empty list |
| `tzOffsetHours` | `utc_offset_seconds / 3600`, rounded to the nearest whole hour (`.round()`). Known limit: half-hour zones such as Newfoundland (-3.5) cannot be represented. |
| `timeZone` | the response's `timezone` string; `''` if absent |
| `periods` | one `HourlyPeriod` per hour, in time order, as below |

### `HourlyPeriod` mapping

| Field | Rule |
|---|---|
| `startTime` | `time` seconds → UTC `DateTime` |
| `temperature` | `temperature_2m`, rounded to int |
| `precipChance` | `precipitation_probability`, int; `null` → 0 |
| `relativeHumidity` | `relative_humidity_2m`, int; `null` → 0 |
| `dewpointF` | `dew_point_2m` as double (already °F); `null` → 0.0 |
| `windSpeedMph` | `wind_speed_10m` as double (already mph); `null` → 0.0 |
| `windDirection` | 16-point compass name from `wind_direction_10m` degrees: N, NNE, NE, ENE, E, ESE, SE, SSE, S, SSW, SW, WSW, W, WNW, NW, NNW. Each point covers ±11.25° around its centre (N covers 348.75°–360° and 0°–11.25°); 360 is N. `null` → `''`. |
| `shortForecast` | text for `weather_code` from the table below; unknown or `null` code → `'Unknown'` |
| `iconUrl` | `''` (no icon is available; `skyCoverPct` falls back to `shortForecast`) |
| `rainInches` | `rain` (inches that hour); `null` → null |
| `snowInches` | `snowfall` (inches that hour); `null` → null |
| `thunderPct` | always `null` |
| `weatherTypes` | map from the table below; empty map `{}` when no precipitation/fog/thunder type applies |

**Hours with a `null` temperature are skipped** (the model has no data there). A `null` in any other array uses the default in the table above.

### `weather_code` table (WMO codes as used by Open-Meteo)

| Code | `shortForecast` | `weatherTypes` |
|---|---|---|
| 0 | Clear | `{}` |
| 1 | Mostly Clear | `{}` |
| 2 | Partly Cloudy | `{}` |
| 3 | Overcast | `{}` |
| 45 | Fog | `{fog: definite}` |
| 48 | Freezing Fog | `{freezing_fog: definite}` |
| 51 | Light Drizzle | `{rain: chance}` |
| 53 | Drizzle | `{rain: likely}` |
| 55 | Heavy Drizzle | `{rain: definite}` |
| 56 | Light Freezing Drizzle | `{freezing_drizzle: chance}` |
| 57 | Freezing Drizzle | `{freezing_drizzle: likely}` |
| 61 | Light Rain | `{rain: chance}` |
| 63 | Rain | `{rain: likely}` |
| 65 | Heavy Rain | `{rain: definite}` |
| 66 | Light Freezing Rain | `{freezing_rain: chance}` |
| 67 | Freezing Rain | `{freezing_rain: likely}` |
| 71 | Light Snow | `{snow: chance}` |
| 73 | Snow | `{snow: likely}` |
| 75 | Heavy Snow | `{snow: definite}` |
| 77 | Snow Grains | `{snow: chance}` |
| 80 | Light Rain Showers | `{rain_showers: chance}` |
| 81 | Rain Showers | `{rain_showers: likely}` |
| 82 | Heavy Rain Showers | `{rain_showers: definite}` |
| 85 | Light Snow Showers | `{snow_showers: chance}` |
| 86 | Snow Showers | `{snow_showers: likely}` |
| 95 | Thunderstorms | `{thunderstorms: likely}` |
| 96 | Thunderstorms With Hail | `{thunderstorms: definite}` |
| 99 | Thunderstorms With Hail | `{thunderstorms: definite}` |

(`chance`, `likely`, `definite` are the coverage words the existing Precip Detail row already understands.)

## Errors

- Non-200 status → throw `OpenMeteoException`. For status 429 the message must mention that the request limit was reached.
- A body that is not valid JSON, or has no `hourly` object → throw `OpenMeteoException`.
- `hourly` present but with zero usable hours → return a result with an empty `periods` list (not an exception).
- Network failure and timeout propagate as exceptions (no swallowing, no fake data).

## Not required

- No caching, no retry, no rate limiting inside this class.
- No metric display logic; the app converts at display time.

## Licence note (for later, not this step)

Free tier: non-commercial use only, under 10,000 calls/day, 5,000/hour and 600/minute; CC-BY 4.0 attribution required ("Weather data by Open-Meteo.com", with a link). Source: https://open-meteo.com/en/terms
