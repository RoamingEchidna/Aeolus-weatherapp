import '../models/saved_location.dart';
import 'cache_service.dart';
import 'location_refresher.dart';

/// Refreshes each of [locations] and saves the result to [cacheService].
///
/// Used by the background sync. Each location is refreshed with its own
/// country, so Canadian and US locations each go to their own forecast
/// source. One failing location does not stop the rest. [onUpdated] runs after
/// each successful save (the background sync posts alert notifications there).
///
/// Returns true if any location failed.
Future<bool> syncPinnedLocations({
  required LocationRefresher refresher,
  required CacheService cacheService,
  required List<SavedLocation> locations,
  Future<void> Function(SavedLocation updated)? onUpdated,
}) async {
  var anyFailed = false;
  for (final loc in locations) {
    try {
      final updated = await refresher.refresh(
        displayName: loc.displayName,
        lat: loc.lat,
        lon: loc.lon,
        cached: loc,
        lastAccessed: loc.lastAccessed,
        countryCode: loc.countryCode,
      );
      // Re-read the list before saving in case the app saved meanwhile.
      cacheService
          .saveAll(cacheService.addOrUpdate(cacheService.loadAll(), updated));
      if (onUpdated != null) await onUpdated(updated);
    } catch (_) {
      anyFailed = true;
    }
  }
  return anyFailed;
}
