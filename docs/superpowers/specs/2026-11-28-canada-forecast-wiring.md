# Canada Forecast Wiring — Contract
_2026-11-28_

Step 2 of Canada support. Step 1 (`OpenMeteoService`, contract in `2026-11-28-open-meteo-forecast-service.md`) exists and is tested. This step connects it to the app so that a user can search for a Canadian city, see its 7-day chart, and have it refresh and cache like a US location.

The goal is to prove **the app** is wired correctly, not the web API. Tests use fake HTTP clients; nothing calls a real server.

## Scope

In scope: location country tag, search, refresh dispatch, provider wiring, background-sync wiring, radar button, attribution line.

Out of scope (later steps): ECCC alerts (Canadian locations simply have an empty alert list), ECCC radar, French text, any change to the NWS code path's behaviour for US locations.

**US behaviour must not change.** Every existing US test keeps passing, and a US location must still be fetched from `NwsService`.

## 1. `SavedLocation.countryCode`

- New field `final String countryCode;`, values `'US'` or `'CA'`. Constructor parameter `this.countryCode = 'US'`.
- `copyWith({String? countryCode})`.
- `toJson()` always writes `'countryCode'`.
- `fromJson()` reads `'countryCode'`; **if the key is missing (data saved by older app versions) or not a string, the value is `'US'`.**
- A location survives the disk cache (`CacheService.saveAll` then `loadAll`) with its `countryCode` intact.

## 2. Search: `NominatimService`

`SuggestionResult` gains `final String countryCode;` (constructor parameter `this.countryCode = 'US'`).
`GeocodingResult` gains `final String countryCode;` (constructor parameter `this.countryCode = 'US'`).

### `suggest(query)` (Photon autocomplete)
- Request `bbox` becomes `-180,18,-52,84` (one box covering the US including Alaska and Hawaii, plus Canada). Everything else about the request is unchanged.
- A result is kept only if its `properties.countrycode` is `'US'` or `'CA'`. Any other country is dropped (the box also covers parts of Greenland, Mexico and Russia).
- Same rules as today for both countries: needs a non-empty `name` and a non-empty `state`; the name must start with the query's city part (case-insensitive); results are de-duplicated by short name; at most 5.
- Short name is `'<name>, <abbr>'`, where `<abbr>` comes from the US state table for US results and from the Canadian table below for Canadian results. If the state/province is not in its table, use the full state/province string, as US does today.
- The result's `countryCode` is the Photon `countrycode` (`'US'` or `'CA'`).

Canadian table (province or territory, as Photon returns it → abbreviation):
Alberta AB, British Columbia BC, Manitoba MB, New Brunswick NB, Newfoundland and Labrador NL, Northwest Territories NT, Nova Scotia NS, Nunavut NU, Ontario ON, Prince Edward Island PE, Quebec QC, Québec QC, Saskatchewan SK, Yukon YT.

### `search(query)` (Nominatim)
- The `countrycodes` parameter becomes `'us,ca'` (was `'us'`). Everything else is unchanged.
- The result's `countryCode` is `address['country_code']` upper-cased (Nominatim returns it lower-case, e.g. `ca`). If `address` or `country_code` is missing, `'US'`.

## 3. Dispatch: `LocationRefresher`

- Constructor gets a new required named parameter `OpenMeteoService openMeteoService`.
- `refresh(...)` gets a new named parameter `String countryCode = 'US'`.
- If `countryCode == 'CA'` the forecast comes from `OpenMeteoService.fetchForecast(lat, lon)`; for anything else it comes from `NwsService.fetchForecast(lat, lon)`. **Exactly one of the two services is called per refresh, once.**
- Everything after the fetch is identical for both: the last 24 hours of cached periods are kept ahead of the new forecast; astro days are calculated offline for the hours the periods cover, using the result's `tzOffsetHours`; UV is merged the same way; `tzOffsetHours` and `timeZone` come from the result; pin and postcode are kept from the cached copy.
- The returned `SavedLocation.countryCode` equals the `countryCode` argument.
- `displayName` is always the caller's (Open-Meteo gives no name).
- If the chosen service throws, `refresh` throws the same exception (no swallowing, and no fallback to the other service).

## 4. `ForecastProvider`

- Constructor gets a new required named parameter `OpenMeteoService openMeteoService` and passes it to its `LocationRefresher`.
- `selectSuggestion(s)` refreshes with `s.countryCode`.
- `searchLocation(query)` refreshes with the geocoding result's `countryCode`.
- `refreshCurrentLocation()` refreshes with the current location's own `countryCode`.
- `refreshPinnedLocations()` refreshes each pinned location with that location's own `countryCode`.
- Any failure from the Open-Meteo path follows the same error handling as an NWS failure: `refreshCurrentLocation` sets `errorMessage = 'Forecast unavailable, showing cached data'` and keeps the cached location; `selectSuggestion` and `searchLocation` set `errorMessage` starting with `'Error: '`; `refreshPinnedLocations` sets `'Some locations failed to refresh, showing cached data'` and one failure does not stop the others.
- A refreshed Canadian location is saved with `countryCode == 'CA'` and shows up as `currentLocation`.

## 5. Background sync wiring

- `lib/background_worker.dart` builds its `LocationRefresher` with an `OpenMeteoService` and refreshes each pinned location with `countryCode: loc.countryCode`. This code runs in a headless background task and cannot be driven from a unit test; it is checked by code review only. (If the test designer sees a way to make it testable with a small seam, say so, but do not require it.)
- `lib/main.dart` builds the `OpenMeteoService` from the shared HTTP client and passes it to `ForecastProvider`.

## 6. Chart screen

- The radar button (tooltip `'Radar'`, `Icons.radar`) is **hidden when the current location's `countryCode` is `'CA'`** (there is no Canadian radar yet). It is still shown when the current location is a US location, and still shown (disabled) when there is no current location.
- When the current location's `countryCode` is `'CA'`, a line of text `Weather data by Open-Meteo.com` is shown on the chart screen below the chart. It is not shown for US locations. (Required by Open-Meteo's CC-BY 4.0 attribution rule. The text is also a tappable link to `https://open-meteo.com/`; tapping it is not tested.)

## 7. Existing tests

Existing tests construct `ForecastProvider` and `LocationRefresher` with the old signatures. The main developer will update those mechanically to pass an `OpenMeteoService`. New tests must use the new signatures from this contract.
