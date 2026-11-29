/// Sun, moon and light-quality times for one calendar day at a location.
///
/// All times are the location's wall clock stored in a UTC [DateTime], so
/// they don't shift with the device's time zone.
class AstroDay {
  final DateTime date; // midnight local time for this calendar day
  final DateTime? beginCivilTwilight;
  final DateTime? sunrise;
  final DateTime? solarNoon;
  final DateTime? sunset;
  final DateTime? endCivilTwilight;
  final DateTime? moonrise;
  final DateTime? moonset;
  final int? uvIndex;
  final String? moonPhase; // e.g. "Waxing Crescent", "Full Moon", etc.

  /// Sun state at the start of the day: 0 night, 1 civil twilight, 2 day.
  /// With the events above this lets the painter fill the whole day, even
  /// when the sun never rises or never sets. Null for data saved by older
  /// versions of the app.
  final int? sunStartLevel;

  /// Whether the moon is above the horizon at the start of the day. Lets the
  /// painter fill a day where the moon neither rises nor sets.
  final bool? moonUpAtStart;

  /// Light band at the start of the day: 0 neither, 1 blue hour, 2 golden
  /// hour. Lets the painter fill a day where the sun stays in one band.
  final int? lightStartBand;

  // Golden / blue hour edges. Morning: blue starts, blue ends and golden
  // starts, golden ends. Evening is the mirror image. Null when the sun never
  // crosses that angle on this day.
  final DateTime? blueHourAmStart;
  final DateTime? goldenHourAmStart;
  final DateTime? goldenHourAmEnd;
  final DateTime? goldenHourPmStart;
  final DateTime? goldenHourPmEnd;
  final DateTime? blueHourPmEnd;

  const AstroDay({
    required this.date,
    this.beginCivilTwilight,
    this.sunrise,
    this.solarNoon,
    this.sunset,
    this.endCivilTwilight,
    this.moonrise,
    this.moonset,
    this.uvIndex,
    this.moonPhase,
    this.sunStartLevel,
    this.moonUpAtStart,
    this.lightStartBand,
    this.blueHourAmStart,
    this.goldenHourAmStart,
    this.goldenHourAmEnd,
    this.goldenHourPmStart,
    this.goldenHourPmEnd,
    this.blueHourPmEnd,
  });

  AstroDay copyWith({int? uvIndex, String? moonPhase}) => AstroDay(
        date: date,
        beginCivilTwilight: beginCivilTwilight,
        sunrise: sunrise,
        solarNoon: solarNoon,
        sunset: sunset,
        endCivilTwilight: endCivilTwilight,
        moonrise: moonrise,
        moonset: moonset,
        uvIndex: uvIndex ?? this.uvIndex,
        moonPhase: moonPhase ?? this.moonPhase,
        sunStartLevel: sunStartLevel,
        moonUpAtStart: moonUpAtStart,
        lightStartBand: lightStartBand,
        blueHourAmStart: blueHourAmStart,
        goldenHourAmStart: goldenHourAmStart,
        goldenHourAmEnd: goldenHourAmEnd,
        goldenHourPmStart: goldenHourPmStart,
        goldenHourPmEnd: goldenHourPmEnd,
        blueHourPmEnd: blueHourPmEnd,
      );

  /// A placeholder for a day with no data. All event fields are null; the
  /// painter draws diagonal hatching. Freshly calculated days are never
  /// sentinels, since they always carry [sunStartLevel].
  factory AstroDay.sentinel(DateTime date) => AstroDay(date: date);

  bool get isSentinel =>
      sunStartLevel == null &&
      beginCivilTwilight == null &&
      sunrise == null &&
      solarNoon == null &&
      sunset == null &&
      endCivilTwilight == null &&
      moonrise == null &&
      moonset == null;

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'beginCivilTwilight': beginCivilTwilight?.toIso8601String(),
        'sunrise': sunrise?.toIso8601String(),
        'solarNoon': solarNoon?.toIso8601String(),
        'sunset': sunset?.toIso8601String(),
        'endCivilTwilight': endCivilTwilight?.toIso8601String(),
        'moonrise': moonrise?.toIso8601String(),
        'moonset': moonset?.toIso8601String(),
        if (uvIndex != null) 'uvIndex': uvIndex,
        if (moonPhase != null) 'moonPhase': moonPhase,
        if (sunStartLevel != null) 'sunStartLevel': sunStartLevel,
        if (moonUpAtStart != null) 'moonUpAtStart': moonUpAtStart,
        if (lightStartBand != null) 'lightStartBand': lightStartBand,
        if (blueHourAmStart != null)
          'blueHourAmStart': blueHourAmStart!.toIso8601String(),
        if (goldenHourAmStart != null)
          'goldenHourAmStart': goldenHourAmStart!.toIso8601String(),
        if (goldenHourAmEnd != null)
          'goldenHourAmEnd': goldenHourAmEnd!.toIso8601String(),
        if (goldenHourPmStart != null)
          'goldenHourPmStart': goldenHourPmStart!.toIso8601String(),
        if (goldenHourPmEnd != null)
          'goldenHourPmEnd': goldenHourPmEnd!.toIso8601String(),
        if (blueHourPmEnd != null)
          'blueHourPmEnd': blueHourPmEnd!.toIso8601String(),
      };

  factory AstroDay.fromStoredJson(Map<String, dynamic> json) {
    DateTime? parse(String key) {
      final s = json[key] as String?;
      return s == null ? null : DateTime.parse(s);
    }

    return AstroDay(
      date: DateTime.parse(json['date'] as String),
      beginCivilTwilight: parse('beginCivilTwilight'),
      sunrise: parse('sunrise'),
      solarNoon: parse('solarNoon'),
      sunset: parse('sunset'),
      endCivilTwilight: parse('endCivilTwilight'),
      moonrise: parse('moonrise'),
      moonset: parse('moonset'),
      uvIndex: json['uvIndex'] as int?,
      moonPhase: json['moonPhase'] as String?,
      sunStartLevel: json['sunStartLevel'] as int?,
      moonUpAtStart: json['moonUpAtStart'] as bool?,
      lightStartBand: json['lightStartBand'] as int?,
      blueHourAmStart: parse('blueHourAmStart'),
      goldenHourAmStart: parse('goldenHourAmStart'),
      goldenHourAmEnd: parse('goldenHourAmEnd'),
      goldenHourPmStart: parse('goldenHourPmStart'),
      goldenHourPmEnd: parse('goldenHourPmEnd'),
      blueHourPmEnd: parse('blueHourPmEnd'),
    );
  }
}
