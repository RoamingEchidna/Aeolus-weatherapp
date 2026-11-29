import 'package:flutter/material.dart';
import '../../constants.dart';
import '../../models/astro_day.dart';
import '../../models/hourly_period.dart';
import '../chart_scale.dart';

/// One band showing golden hour (amber) and blue hour (blue) over a dark
/// background. The two never overlap: they meet where the sun is 4 degrees
/// below the horizon.
class GoldenBlueRow extends StatelessWidget {
  final List<HourlyPeriod> periods;
  final List<AstroDay> astroDays;
  final double height;

  const GoldenBlueRow({
    super.key,
    required this.periods,
    required this.astroDays,
    this.height = 50.0,
  });

  @override
  Widget build(BuildContext context) {
    final scale = ChartScale.of(context);
    final totalWidth = periods.length * scale.pixelsPerHour;
    return SizedBox(
      width: totalWidth,
      height: height,
      child: CustomPaint(
        size: Size(totalWidth, height),
        painter: GoldenBluePainter(
          astroDays: astroDays,
          windowStart: scale.toLocationTime(periods.first.startTime),
          pixelsPerHour: scale.pixelsPerHour,
          frameColor: Theme.of(context).colorScheme.outline.withAlpha(120),
        ),
      ),
    );
  }
}

class GoldenBluePainter extends CustomPainter {
  final List<AstroDay> astroDays;
  final DateTime windowStart;
  final double pixelsPerHour;
  final Color frameColor;

  const GoldenBluePainter({
    required this.astroDays,
    required this.windowStart,
    required this.pixelsPerHour,
    required this.frameColor,
  });

  double _xFor(DateTime dt) =>
      dt.difference(windowStart).inMinutes / 60.0 * pixelsPerHour;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = kColorAstroNight,
    );

    for (final day in astroDays) {
      // Days from older app versions have no light data; leave them dark.
      final startBand = day.lightStartBand;
      if (startBand == null) continue;

      final dayStart = day.date;
      final dayEnd = DateTime.utc(day.date.year, day.date.month, day.date.day + 1);

      // Band after each event: 1 blue, 2 golden, 0 neither.
      final events = <(DateTime, int)>[
        if (day.blueHourAmStart != null) (day.blueHourAmStart!, 1),
        if (day.goldenHourAmStart != null) (day.goldenHourAmStart!, 2),
        if (day.goldenHourAmEnd != null) (day.goldenHourAmEnd!, 0),
        if (day.goldenHourPmStart != null) (day.goldenHourPmStart!, 2),
        if (day.goldenHourPmEnd != null) (day.goldenHourPmEnd!, 1),
        if (day.blueHourPmEnd != null) (day.blueHourPmEnd!, 0),
      ]..sort((a, b) => a.$1.compareTo(b.$1));

      var band = startBand;
      var cursor = dayStart;
      for (final e in events) {
        _fill(canvas, cursor, e.$1, band, size);
        cursor = e.$1;
        band = e.$2;
      }
      _fill(canvas, cursor, dayEnd, band, size);
    }

    final framePaint = Paint()
      ..color = frameColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(0, 0), Offset(size.width, 0), framePaint);
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), framePaint);
  }

  void _fill(Canvas canvas, DateTime from, DateTime to, int band, Size size) {
    if (band == 0) return;
    final x0 = _xFor(from).clamp(0.0, size.width);
    final x1 = _xFor(to).clamp(0.0, size.width);
    if (x1 <= x0) return;
    canvas.drawRect(
      Rect.fromLTWH(x0, 0, x1 - x0, size.height),
      Paint()..color = band == 1 ? kColorAstroBlueHour : kColorAstroGoldenHour,
    );
  }

  @override
  bool shouldRepaint(GoldenBluePainter old) =>
      old.astroDays != astroDays ||
      old.windowStart != windowStart ||
      old.pixelsPerHour != pixelsPerHour ||
      old.frameColor != frameColor;
}
