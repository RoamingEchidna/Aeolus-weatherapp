import 'hourly_period.dart';
import 'weather_alert.dart';
import 'astro_day.dart';

class SavedLocation {
  final String displayName;
  final double lat;
  final double lon;
  final DateTime lastAccessed;
  final List<HourlyPeriod> cachedForecast;
  final List<WeatherAlert> cachedAlerts;
  final DateTime cacheTimestamp;
  final List<AstroDay> cachedAstroData;
  final bool isPinned;
  final String? postcode;
  final int tzOffsetHours;
  final String timeZone;

  /// Where the forecast comes from: 'US' (NWS) or 'CA' (Open-Meteo). Set when
  /// the location is created; locations saved by older versions are 'US'.
  final String countryCode;

  const SavedLocation({
    required this.displayName,
    required this.lat,
    required this.lon,
    required this.lastAccessed,
    required this.cachedForecast,
    required this.cachedAlerts,
    required this.cacheTimestamp,
    this.cachedAstroData = const [],
    this.isPinned = false,
    this.postcode,
    this.tzOffsetHours = 0,
    this.timeZone = '',
    this.countryCode = 'US',
  });

  SavedLocation copyWith({
    String? displayName,
    double? lat,
    double? lon,
    DateTime? lastAccessed,
    List<HourlyPeriod>? cachedForecast,
    List<WeatherAlert>? cachedAlerts,
    DateTime? cacheTimestamp,
    List<AstroDay>? cachedAstroData,
    bool? isPinned,
    String? postcode,
    int? tzOffsetHours,
    String? timeZone,
    String? countryCode,
  }) {
    return SavedLocation(
      displayName: displayName ?? this.displayName,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      lastAccessed: lastAccessed ?? this.lastAccessed,
      cachedForecast: cachedForecast ?? this.cachedForecast,
      cachedAlerts: cachedAlerts ?? this.cachedAlerts,
      cacheTimestamp: cacheTimestamp ?? this.cacheTimestamp,
      cachedAstroData: cachedAstroData ?? this.cachedAstroData,
      isPinned: isPinned ?? this.isPinned,
      postcode: postcode ?? this.postcode,
      tzOffsetHours: tzOffsetHours ?? this.tzOffsetHours,
      timeZone: timeZone ?? this.timeZone,
      countryCode: countryCode ?? this.countryCode,
    );
  }

  factory SavedLocation.fromJson(Map<String, dynamic> json) {
    return SavedLocation(
      displayName: json['displayName'] as String,
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      lastAccessed: DateTime.parse(json['lastAccessed'] as String),
      cachedForecast: (json['cachedForecast'] as List<dynamic>)
          .map((e) => HourlyPeriod.fromStoredJson(e as Map<String, dynamic>))
          .toList(),
      cachedAlerts: (json['cachedAlerts'] as List<dynamic>)
          .map((e) => WeatherAlert.fromStoredJson(e as Map<String, dynamic>))
          .toList(),
      cacheTimestamp: DateTime.parse(json['cacheTimestamp'] as String),
      cachedAstroData: json.containsKey('cachedAstroData')
          ? (json['cachedAstroData'] as List<dynamic>)
              .map((e) => AstroDay.fromStoredJson(e as Map<String, dynamic>))
              .toList()
          : [],
      isPinned: json.containsKey('isPinned') && json['isPinned'] == true,
      postcode: json['postcode'] as String?,
      tzOffsetHours: (json['tzOffsetHours'] as num?)?.toInt() ?? 0,
      timeZone: (json['timeZone'] as String?) ?? '',
      countryCode:
          json['countryCode'] is String ? json['countryCode'] as String : 'US',
    );
  }

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'lat': lat,
        'lon': lon,
        'lastAccessed': lastAccessed.toIso8601String(),
        'cachedForecast': cachedForecast.map((p) => p.toJson()).toList(),
        'cachedAlerts': cachedAlerts.map((a) => a.toJson()).toList(),
        'cacheTimestamp': cacheTimestamp.toIso8601String(),
        'cachedAstroData': cachedAstroData.map((d) => d.toJson()).toList(),
        'isPinned': isPinned,
        if (postcode != null) 'postcode': postcode,
        'tzOffsetHours': tzOffsetHours,
        'timeZone': timeZone,
        'countryCode': countryCode,
      };
}
