import '../../models/astro_day.dart';

/// Where one moon-phase icon goes on the Lunar row.
class MoonIconSpot {
  /// Centre of the icon, in pixels from the left edge of the row.
  final double centerX;

  /// The phase name to draw (e.g. "Waxing Crescent"), from the day the icon
  /// sits in.
  final String? phase;

  const MoonIconSpot(this.centerX, this.phase);
}

/// One icon per time the moon is up, from moonrise to moonset, placed at the
/// middle of that stretch.
///
/// Rise and set are paired across midnight, so a moon that rises on one day
/// and sets on the next gets one icon, not two. Only the ends of the data can
/// be missing a rise or a set; then the icon goes in the middle of the part we
/// can see.
///
/// The icon is kept fully inside the row ([inset] px from each edge), so it
/// never falls off the end or sits on the edge line. A stretch with no overlap
/// with the row gets no icon.
///
/// [xFor] maps a time to pixels from the left edge of the row.
List<MoonIconSpot> layoutMoonIcons({
  required List<AstroDay> days,
  required double Function(DateTime) xFor,
  required double totalWidth,
  double iconSize = 18,
  double inset = 2,
}) {
  final real = days.where((d) => !d.isSentinel).toList();
  if (real.isEmpty) return const [];

  // All rises and sets in time order.
  final events = <(DateTime, bool)>[
    for (final d in real) ...[
      if (d.moonrise != null) (d.moonrise!, true),
      if (d.moonset != null) (d.moonset!, false),
    ],
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  // Pair each rise with the set that follows it.
  final passes = <(DateTime?, DateTime?)>[];
  if (events.isEmpty) {
    // No rise or set anywhere: up the whole time, or down the whole time.
    if (real.first.moonUpAtStart == true) passes.add((null, null));
  } else {
    var i = 0;
    while (i < events.length) {
      final e = events[i];
      if (e.$2) {
        if (i + 1 < events.length && !events[i + 1].$2) {
          passes.add((e.$1, events[i + 1].$1));
          i += 2;
        } else {
          passes.add((e.$1, null)); // set is past the end of the data
          i += 1;
        }
      } else {
        passes.add((null, e.$1)); // rise is before the start of the data
        i += 1;
      }
    }
  }

  final lo = iconSize / 2 + inset;
  final hi = totalWidth - lo;
  final spots = <MoonIconSpot>[];
  for (final (rise, set) in passes) {
    final x0 = rise != null ? xFor(rise) : 0.0;
    final x1 = set != null ? xFor(set) : totalWidth;
    if (x1 <= 0 || x0 >= totalWidth) continue; // nothing of it is on screen

    var cx = (x0 + x1) / 2;
    cx = hi < lo ? totalWidth / 2 : cx.clamp(lo, hi);

    // Phase of the day the middle of the stretch falls in.
    final DateTime mid;
    if (rise != null && set != null) {
      mid = rise.add(set.difference(rise) ~/ 2);
    } else {
      mid = rise ?? set ?? real.first.date;
    }
    spots.add(MoonIconSpot(cx, _phaseAt(real, mid)));
  }
  return spots;
}

String? _phaseAt(List<AstroDay> days, DateTime t) {
  for (final d in days) {
    if (d.date.year == t.year && d.date.month == t.month && d.date.day == t.day) {
      return d.moonPhase;
    }
  }
  return t.isBefore(days.first.date) ? days.first.moonPhase : days.last.moonPhase;
}
