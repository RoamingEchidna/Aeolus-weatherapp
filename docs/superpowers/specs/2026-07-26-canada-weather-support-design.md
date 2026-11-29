# Canada Weather Data Support — Design Spec
_2026-07-26_

## Overview

Add support for Canadian locations using Environment and Climate Change Canada's **MSC GeoMet** services (forecast, alerts, radar) as a second data source alongside the existing NWS (`api.weather.gov`) integration. The guiding principle: **all Canada-specific parsing, units, and quirks stay isolated in a Canada-only layer**, which then hands off data to the app in the exact same internal shapes (`HourlyPeriod`, `WeatherAlert`, `NwsForecastResult`-equivalent, radar frame PNGs) that `NWS` already produces. Everything downstream — `ForecastProvider`, the UI, the chart, the disk cache, notifications, background sync — needs **zero or near-zero changes**.

Today there is no `WeatherService` interface; `ForecastProvider` calls `NwsService` directly, and `NominatimService` hardcodes US-only search. This doc introduces the minimum abstraction needed to add a second country without a broad refactor.

---

## Verification Findings (2026-11-28) — supersede conflicting statements below

Checked against the live API (`citypageweather-realtime/items/on-143`, Toronto) and the other collections the API lists. Where this section disagrees with the rest of the document, this section wins. The "Resolved" item 1 at the bottom was wrong and has been corrected.

1. **Hourly data is 24 hours, not ~7 days.** `hourlyForecastGroup.hourlyForecasts` had 24 entries (2026-11-29T03:00Z to 2026-11-30T02:00Z). NWS gives about 156 hourly periods, and the chart is built for a 7-day window. Beyond hour 24 ECCC gives only `forecastGroup.forecasts`: 12 half-day entries (day/night) with text, a high or low, `precipitation.precipPeriods`, `winds`, `relativeHumidity` and `cloudPrecip`.
2. **Hourly entries carry few fields.** The only keys seen across all 24 entries: `condition`, `iconCode`, `lop`, `temperature`, `timestamp`, `uv`, `wind` (speed and direction only). There is **no** humidity, dewpoint, gust, wind chill, or rain/snow amount per hour. Those exist only in `currentConditions` (`dewpoint`, `relativeHumidity`, `pressure`, `windChill`, `temperature`, `wind` with gust and bearing) and so describe "now", not the forecast.
3. **Numbers are bilingual too, not only text.** `currentConditions` values look like `{"value": {"en": 78, "fr": 78}}`. Hourly `temperature.value.en` and `lop.value.en` are nested the same way. Hourly `timestamp` is a flat ISO string, but `currentConditions.timestamp` is `{"en": ..., "fr": ...}`. The parser must index `['en']` for numbers as well as text.
4. **Wind direction is a compass code in the response's language,** and a special value `VR` means "variable direction". `bearing` (degrees) exists only in current conditions.
5. **`warnings` was an empty array** in the sample. The shape of a non-empty `warnings[]` was not observed on a live item and must be confirmed before parsing (see Alerts).
6. **Model data does not fill the gap.** `prognos-hrdps-realtime` and `prognos-gdps-realtime` are statistically post-processed forecasts keyed to **stations** (`prognos_station_id`), not a lat/lon grid. Each feature is one variable at one lead time, so a 48-hour series is about 48 features per variable, and a query for station 3637 returned only `AirTemp` in its first 500 rows. Building a per-location hourly series from this would need many requests and a station lookup like the 844-site one, so it is **not** a replacement for `citypageweather-realtime`.
7. **A separate `weather-alerts` collection exists and supports `bbox`.** A Toronto bbox query worked (0 matches, meaning no active alerts at that time). This may allow alerts by coordinates, without the nearest-site step, and may carry fuller CAP-style text than the city-page `warnings[]`. Its item shape was not observed (no active alert to inspect) and must be checked against a live alert before relying on it.
8. **Sun, moon and Golden/Blue Hour already work for Canada.** The offline `AstroCalculator` (added for GitHub issue #1) works at any latitude, so no ECCC work is needed for those rows. OpenUV is global.

**Consequences for the design:**
- `EccService` cannot return the same `HourlyPeriod` fields as NWS. Either the missing fields become null and the rows that need them are hidden for Canadian locations, or the chart handles a shorter window. Which one is an open decision (see below).
- The `NwsForecastResult`-equivalent return type is still fine, but `periods` will be about 24 long, not about 156.

**Decision (2026-11-28): forecasts for Canada come from Open-Meteo, not from ECCC's city page.** Open-Meteo's `gem_seamless` model (built on Environment Canada's GEM models) returned 168 hourly entries with temperature, humidity, dewpoint, rain, snowfall, wind, gusts, cloud cover, chance of precipitation and weather code for the same Toronto point, with no key or account. It takes any lat/lon, so the 844-site lookup is no longer needed for forecasts. ECCC stays the source for **alerts and radar**. The contract for the new service is in `2026-11-28-open-meteo-forecast-service.md`. Where the rest of this document describes `EccService.fetchForecast` and the hourly parsing of `citypageweather-realtime`, that part is **replaced** by `OpenMeteoService`; the alert, radar, dispatch and search sections still apply. MET Norway (`api.met.no`, keyless, needs a User-Agent) was checked and rejected as a backup because its instant data lacks dewpoint, gusts and precipitation amounts.

---

## Design Principle: Containment

No ECCC-specific type, unit, or format leaks past the new `EccService` boundary. Concretely:

- ECCC returns metric (°C, km/h, mm) and ISO 8601 timestamps — conversion to the app's existing **imperial-native internal model** (matching how `NwsService` already stores `dewpointF`, `windSpeedMph`, inches) happens *inside* `EccService`, not in `ForecastProvider` or the UI. This preserves the existing metric-display toggle (`ForecastProvider.useMetric`) without any changes to `scrollable_chart.dart`.
- ECCC alert/CAP payloads are mapped into the existing `WeatherAlert` model (same fields: `event`, `severity`, `headline`, `description`, `instruction`, `onset`, `expires` as real `DateTime` objects — never pre-formatted strings). Because `DateTime` is locale-agnostic, no date-ordering (DD/MM vs MM/DD) issue can leak in at the model layer; formatting only happens at display time via `intl`'s `DateFormat`, which is already locale-safe.
- ECCC's warning data (see Alerts below) uses a colour-level vocabulary (`yellow`/`red`/etc.), not NWS's `Extreme`/`Severe`/`Moderate`/`Minor` strings, so a small translation table **is** needed inside `EccService` — this corrects an earlier assumption in this doc that the two would match 1:1 as fellow CAP implementations (resolved during research; see Alerts section).
- Radar frames are normalized to the same PNG-over-lat/lon-bbox shape `RadarFrameCache` already caches by; the cache class is reused unmodified.

---

## New File: `lib/services/ecc_service.dart`

Mirrors `NwsService`'s public shape so `ForecastProvider` can call it the same way.

```dart
class EccService {
  Future<NwsForecastResult> fetchForecast(double lat, double lon);
}
```

Internally:

- **Forecast + current conditions + alerts, in one call, but site-keyed, not coordinate-keyed** (important correction — see below): GeoMet-OGC-API's `citypageweather-realtime` collection (`https://api.weather.gc.ca/collections/citypageweather-realtime/items`, plain GeoJSON) bundles everything the app needs in one structured response — no XML parsing required, no extra `pubspec.yaml` dependency. This is the same underlying "citypage_weather" product the well-established `env_canada` Python library (used by Home Assistant's official Canada integration) is built on, which is a good sign of stability. Confirmed item shape:
  - `properties.currentConditions.{temperature,wind,relativeHumidity,pressure,dewpoint}.value` — current conditions, no separate observation-station call needed (better than NWS's approach, which derives "now" from the first hourly period).
  - `properties.hourlyForecastGroup.hourlyForecasts[]` — each with `timestamp` (ISO 8601), `temperature.value`, `condition`, `wind.{speed,direction}.value`, `humidex.value`, `lop` (probability of precipitation, %), `iconCode.value`. Maps cleanly onto `HourlyPeriod` field-for-field; convert `°C → °F` and `km/h → mph` on parse (reuse the existing `celsiusToFahrenheit` helper from `hourly_period.dart` rather than duplicating it).
  - `properties.warnings[]` — each with `description`, `alertColourLevel` (`yellow`/`red`/etc.), `expiryTime`, `type`, `url`.
  - **All user-facing text fields (`condition`, warning `description`, daily `cloudPrecip`, etc.) are bilingual objects — `{"en": "...", "fr": "..."}` — not flat strings.** `EccService` must always index `['en']`; a naive direct string assignment will crash or store a `Map` where a `String` is expected.
- **Correction to the original design: the collection is keyed to ~844 fixed named sites (e.g. `id: "mb-7"`, `name: {en: "Vita"}`), not arbitrary lat/lon** — there is no bbox/`nearby=` query parameter on this endpoint. This means `EccService.fetchForecast(lat, lon)` cannot query GeoMet directly by coordinates the way `NwsService` queries `/points/{lat},{lon}`. It needs a **client-side nearest-site lookup** first: ship a static CSV/JSON of the ~844 site IDs + their lat/lon (sourced once from GeoMet's site list, analogous to what `env_canada` bundles), do a haversine nearest-match locally (the app already has haversine math in `radar_service.dart` — reuse it), then call `citypageweather-realtime/items/{siteId}`. This is the single biggest architectural difference from the NWS integration and should be scoped as its own implementation task, not folded silently into "fetch and parse."
- **Alerts**: map `citypageweather-realtime`'s `warnings[]` into `WeatherAlert`. Unlike NWS's CAP `severity` enum (`Extreme`/`Severe`/`Moderate`/`Minor`), ECCC's citypage warnings expose an `alertColourLevel` (colour-coded, not CAP-severity-coded) — **this needs an explicit translation table** in `EccService` (e.g. `red → Severe`, `yellow → Moderate`), which is a genuine new piece of logic, not a free field-rename as originally assumed. `description.en` maps to `WeatherAlert.headline`/`event`; `expiryTime` maps to `expires`; there's no separate `onset`/`instruction` field in this feed, so those can default to `DateTime.now()` / empty string respectively, or `properties.warnings[].url` can optionally be fetched for full CAP detail later if that gap matters in practice.
- **Location gate**: unlike NWS's reactive 404-based `NwsUnsupportedLocationException`, GeoMet has no natural "out of bounds" error for a lat/lon outside Canada. The nearest-site lookup above doubles as this gate in practice — if the nearest of the ~844 sites is implausibly far (e.g. >200km, mirroring `RadarService.maxStationDistanceKm`'s existing pattern), throw an `EccUnsupportedLocationException` instead of silently returning a distant site's data.
- **Timezone**: `citypageweather-realtime` timestamps are ISO 8601 with explicit UTC offsets; derive `tzOffsetHours` + `timeZone` from the offset on the first hourly period, matching how `NwsForecastResult` already carries those fields.

---

## New File: `lib/services/radar_sources/ecc_radar_source.dart`

Canada radar via GeoMet WMS, reusing existing generic pieces:

- Confirmed layers at `https://geo.weather.gc.ca/geomet` (WMS 1.3.0, `GetCapabilities`/`GetMap`, same pattern the existing `RadarSource` already speaks against NOAA's GeoServer): `RADAR_1KM_RRAI` (rain rate, mm/hr) and `RADAR_1KM_RSNO` (snow rate, cm/hr) — a 1km North-American-domain composite, updated every 6 minutes, with 3 hours of historical frames exposed via the WMS time dimension (vs. NOAA's frame count/interval, which should be checked against `radar_screen.dart`'s playback-window assumptions during implementation). There's no single combined reflectivity (dBZ) layer analogous to `conus_bref_qcd` — v1 should default to `RADAR_1KM_RRAI` and swap to `RADAR_1KM_RSNO` when the forecast indicates snow, or overlay both.
- **`RadarSource`'s WMS-building logic is extended with a second base-URL + layer-name variant rather than rewritten.**
- No per-station lookup is needed for Canada in v1 — always use the national composite (simpler than replicating NWS's `WSR-88D` nearest-station logic; Canadian radar station-level WMS layers can be a later enhancement).
- `RadarFrameCache` is reused as-is — it's already generic over `sourceKey`/`lat`/`lon`/`utcMillis`, so Canada frames just get a different `sourceKey` prefix (e.g. `radar_ecc_...`) and coexist in the same cache with no eviction-logic changes.
- `radar_screen.dart` picks which `RadarSource` to construct based on the location's country (see Dispatch below), otherwise its playback/scrubber/speed-control code is untouched.

---

## Dispatch: picking NWS vs ECCC per location

Add a single field to carry country context through the existing flow, rather than threading a country parameter through every call:

- `SavedLocation` gets a new field `countryCode` (`'US'` or `'CA'`), set once at the point a location is created (search result or pinned location), never re-derived downstream.
- `ForecastProvider._fetchAndSave` branches once, at the top: `final result = loc.countryCode == 'CA' ? await _eccService.fetchForecast(lat, lon) : await _nwsService.fetchForecast(lat, lon);`. Both branches return the same `NwsForecastResult` type (consider renaming to `ForecastResult` in this pass, since it's no longer NWS-exclusive — a mechanical rename, not a behavior change).
- `radar_screen.dart` does the analogous branch when constructing its `RadarSource`.
- `main.dart` constructs and wires `EccService(client: client)` alongside the existing `NwsService`/`NominatimService` construction.

This keeps the "contained" property: `ForecastProvider`, UI, cache, and notifications only ever see `countryCode` as an opaque tag used once for dispatch — no US/Canada-specific logic exists in those layers.

---

## Location Search: `nominatim_service.dart`

Currently hardcoded to US-only in two places (`nominatim_service.dart:85` `countrycode != 'US'` filter on Photon `suggest()`, and `:113` `countrycodes: 'us'` on Nominatim `search()`). Changes:

- Broaden the Photon `bbox` to cover Canada (roughly `-141,41,-52,84`, unioned with the existing CONUS+AK+HI box).
- Change the country filter from a single hardcoded `'US'` check to an allow-list: `{'US', 'CA'}`.
- Change Nominatim's `countrycodes` param from `'us'` to `'us,ca'`.
- Add a `_kProvinceAbbr` map (Canadian provinces/territories: ON, QC, BC, AB, etc.) alongside the existing `_kStateAbbr`, used the same way for short-name formatting.
- Each search result already carries a `countrycode` from Photon/Nominatim — surface it into the new `SavedLocation.countryCode` field described above at the point a location is pinned/selected, so it only needs to be read once, not re-queried later.

---

## Units and Locale Formatting

- **Storage**: internal model stays imperial-native (°F, mph, inches) regardless of source, exactly as today — `EccService` converts on ingest, matching what `NwsService` already effectively does (NWS's own gridpoint API is metric internally too; `nws_service.dart:137`'s mm→inch conversion is precedent for this exact pattern).
- **Display**: the existing `ForecastProvider.useMetric` toggle and `scrollable_chart.dart` conversions already handle metric display for both sources without changes — a Canadian user toggling to metric gets the same code path a US user gets today.
- **Dates**: never format dates manually with slash-separated numeric strings assuming an ordering. `WeatherAlert.onset`/`expires` and `HourlyPeriod` timestamps stay as `DateTime` end-to-end; any place currently doing manual `'${month}/${day}'`-style formatting should be flagged and switched to `intl`'s `DateFormat.MMMd()`/`DateFormat.yMd()` (locale-aware) during implementation — this avoids a US-reader-only "7/26" string showing up for a Canadian location where day-first (`26/07`) or ISO (`2026-07-26`) may be expected. This is a pre-existing UI concern, not new ECCC logic, but should be swept during this feature's implementation since it's when it'll first matter.
- **Distances**: `RadarSource`'s `maxStationDistanceKm` and haversine math are already metric internally, so no change needed there.

---

## Confirmed Deployment Details (verified directly against GeoMet's live services and official docs)

- **Licence**: MSC/GeoMet data is covered by the **Environment and Climate Change Canada Data Servers End-use Licence v2.1** — a distinct licence, not the general Open Government Licence – Canada. Requirements confirmed:
  - **Attribution required somewhere in the app** (e.g. an About/Sources screen) — acceptable text: `"Data Source: Environment and Climate Change Canada"`, plus a link to the licence where practical.
  - Commercial/app use is explicitly permitted, royalty-free.
  - **Alerts specifically must be reproduced without alteration of content or intent.** This means `EccService` must pass `warnings[].description.en` through **verbatim** into `WeatherAlert.headline`/`description` — no paraphrasing, truncation, or re-summarizing of alert text, which is a firmer constraint than how NWS alert text is currently treated.
  - Data is provided "as is" with liability disclaimed — no action needed beyond not implying official-forecast-office endorsement.
- **`citypageweather-realtime` has no geographic query support** — confirmed via the collection's own `/queryables` endpoint: only `identifier`, `name`, `region`, and weather-property fields are queryable, no `bbox`/lat/lon/distance operator exists server-side. This reconfirms the client-side nearest-site lookup described above is not optional — it's required by the API's actual shape, not just a design preference.
- **Radar WMS (`RADAR_1KM_RRAI`/`RADAR_1KM_RSNO`)**, confirmed via live `GetCapabilities`:
  - **EPSG:4326 is supported** (among 54 CRS options), so `RadarSource`'s existing bbox-building code can target the same CRS it already uses for NOAA — no coordinate-transform logic needed.
  - **The time dimension is delivered as a single ISO 8601 interval string** (`start/end/PT6M`, e.g. `2026-07-26T13:42:00Z/2026-07-26T16:42:00Z/PT6M`), **not a comma-separated list of discrete timestamps.** Confirm during implementation whether the existing `GetCapabilities` parser in `radar_service.dart`/`RadarSource` (written against NOAA's GeoServer) already handles the interval form or only a discrete list — this is the one concrete "may not just work by pointing at a new URL" risk in the radar piece, since generating the playback frame list means stepping the interval by `PT6M` client-side rather than reading it off a list.
  - `GetMap` supports `image/png`, `image/jpeg`, `image/webp` — PNG (what `RadarFrameCache` already assumes) is available, no cache-format changes needed.
- **Rate limits**: GeoMet's own docs state access is "anonymous and free of charge" with no published quota, but no explicit rate-limit number or WAF/throttling policy is documented either. Treat this the same conservative way the app already treats NWS — no aggressive polling, respect the existing radar-frame disk cache to avoid re-fetching frames — rather than assuming unlimited throughput.

---

## What Is Not In Scope

- French-language support (Canada is officially bilingual; ECCC data is available in French, but the app has no i18n framework today — English-only ECCC data is fine for v1).
- Per-station Canadian radar (v1 uses the national composite only).
- Historical/climate-normals data from GeoMet.
- Any UI language/locale switcher — only the underlying date/number *formatting* calls need to be locale-safe, not a full i18n pass.
- Marine, aviation, or other specialized ECCC products.

---

## Resolved (previously Open Questions)

1. **Forecast granularity** — **NOT resolved; the earlier answer was wrong** (see "Verification Findings"). `hourlyForecasts[]` gives only 24 hours with temperature, wind speed and direction, condition, PoP, UV and icon code. It is not comparable to NWS's `forecastHourly`. The PROGNOS model collections are station-based and do not close the gap.
2. **Machine-parseable alert format** — resolved, and better than expected: the same `citypageweather-realtime` response includes a `warnings[]` array as plain JSON, so the raw CAP-XML datamart feed (`dd.weather.gc.ca/today/alerts/cap/...`) is **not needed at all** — no XML parser dependency required. Tradeoff: this feed's `warnings[]` is a simplified colour-coded summary (see Alerts section above), not full CAP (`urgency`/`certainty`/`instruction` aren't present) — acceptable for v1's notification/badge use case, revisit only if the app later wants full CAP-detail alert text.
3. **Radar layer names** — resolved: `RADAR_1KM_RRAI` (rain) / `RADAR_1KM_RSNO` (snow), confirmed above.

No remaining open questions block writing an implementation plan.
