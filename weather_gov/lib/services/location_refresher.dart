import '../models/saved_location.dart';
import 'nws_service.dart';
import 'open_meteo_service.dart';
import 'openuv_service.dart';
import 'astro_calculator.dart';

/// Fetches a fresh forecast and UV data, calculates sun/moon times, for one location and merges
/// it with that location's cached copy.
///
/// Shared by [ForecastProvider] and the WorkManager background isolate, so it
/// must stay free of Flutter UI and ChangeNotifier code. Saving the result is
/// left to the caller, since the two save differently.
class LocationRefresher {
  final NwsService _nwsService;
  final OpenMeteoService _openMeteoService;
  final AstroCalculator _astroCalculator;
  final OpenUvService _openUvService;

  LocationRefresher({
    required NwsService nwsService,
    required OpenMeteoService openMeteoService,
    AstroCalculator astroCalculator = const AstroCalculator(),
    required OpenUvService openUvService,
  })  : _nwsService = nwsService,
        _openMeteoService = openMeteoService,
        _astroCalculator = astroCalculator,
        _openUvService = openUvService;

  /// [cached] is the previous copy of this location, if any. Its pin and
  /// postcode are kept, its UV readings are reused instead of refetched, and
  /// its last 24 hours of periods are kept ahead of the new forecast.
  ///
  /// [lastAccessed] defaults to now. The background sync passes the old value
  /// so a refresh doesn't reorder the drawer.
  Future<SavedLocation> refresh({
    required String displayName,
    required double lat,
    required double lon,
    SavedLocation? cached,
    String? postcode,
    DateTime? lastAccessed,
    String countryCode = 'US',
  }) async {
    final now = DateTime.now();

    // Exactly one forecast source per location: Canada uses Open-Meteo,
    // everything else uses NWS.
    final result = countryCode == 'CA'
        ? await _openMeteoService.fetchForecast(lat, lon)
        : await _nwsService.fetchForecast(lat, lon);

    // Prepend cached periods from the past 24 hours that predate the new fetch.
    final lookback = now.subtract(const Duration(hours: 24));
    final newStart =
        result.periods.isNotEmpty ? result.periods.first.startTime : now;
    final yesterdayPeriods = (cached?.cachedForecast ?? const [])
        .where((p) =>
            !p.startTime.isBefore(lookback) && p.startTime.isBefore(newStart))
        .toList();
    final allPeriods = [...yesterdayPeriods, ...result.periods];

    // Sun/moon times are calculated offline, only for the hours the chart has
    // weather for. The calculation needs the time zone offset from NWS.
    final astroStart = allPeriods.isNotEmpty ? allPeriods.first.startTime : now;
    final astroEnd = allPeriods.isNotEmpty
        ? allPeriods.last.startTime.add(const Duration(hours: 1))
        : now.add(const Duration(days: 7));
    final rawAstroDays = _astroCalculator.compute(
      lat: lat,
      lon: lon,
      windowStart: astroStart,
      windowEnd: astroEnd,
      tzOffsetHours: result.tzOffsetHours,
    );

    // Fetch UV only for days the cache is missing, plus today.
    final existingUv = <String, int>{
      for (final d in cached?.cachedAstroData ?? const [])
        if (d.uvIndex != null) _dayKey(d.date): d.uvIndex!,
    };
    final uvMap = await _openUvService.fetchUvForWindow(
      lat: lat,
      lon: lon,
      existing: existingUv,
      windowStart: now,
    );
    final astroDays = rawAstroDays.map((d) {
      final uv = uvMap[_dayKey(d.date)];
      return uv != null ? d.copyWith(uvIndex: uv) : d;
    }).toList();

    return SavedLocation(
      displayName: displayName,
      lat: lat,
      lon: lon,
      lastAccessed: lastAccessed ?? now,
      cachedForecast: allPeriods,
      cachedAlerts: result.alerts,
      cacheTimestamp: now,
      cachedAstroData: astroDays,
      isPinned: cached?.isPinned ?? false,
      postcode: postcode ?? cached?.postcode,
      tzOffsetHours: result.tzOffsetHours,
      timeZone: result.timeZone,
      countryCode: countryCode,
    );
  }

  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
