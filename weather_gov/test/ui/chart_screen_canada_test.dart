import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:weather_gov/models/hourly_period.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/providers/forecast_provider.dart';
import 'package:weather_gov/providers/settings_provider.dart';
import 'package:weather_gov/services/openuv_service.dart';
import 'package:weather_gov/ui/chart_screen.dart';

import '../helpers/canada_fakes.dart';

const _attribution = 'Weather data by Open-Meteo.com';

List<HourlyPeriod> _periods() {
  final start = DateTime.now().toUtc().subtract(const Duration(hours: 2));
  return List.generate(
      48, (i) => periodAt(start.add(Duration(hours: i)), temperature: 40 + i % 12));
}

SavedLocation _loc(String name, String countryCode) => SavedLocation(
      displayName: name,
      lat: 43.65,
      lon: -79.38,
      lastAccessed: DateTime(2026, 1, 1),
      cachedForecast: _periods(),
      cachedAlerts: const [],
      cacheTimestamp: DateTime(2026, 1, 1),
      countryCode: countryCode,
    );

Future<ForecastProvider> _pump(
  WidgetTester tester, {
  SavedLocation? current,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final h = await makeHarness();
  if (current != null) {
    h.provider.restoreLocation(current, wasCurrent: true);
  }
  final settings = SettingsProvider(
      prefs: h.prefs, openUvService: OpenUvService(client: fakeUv()));

  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: h.provider),
    ],
    child: const MaterialApp(home: ChartScreen()),
  ));
  await tester.pump();
  expect(tester.takeException(), isNull);
  return h.provider;
}

/// Runs [body], then removes the screen so its 30 s timer is cancelled.
void _test(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
  });
}

Finder get _radarButton => find.widgetWithIcon(IconButton, Icons.radar);

void main() {
  group('ChartScreen radar button and attribution', () {
    _test('CA location: radar hidden, attribution shown', (tester) async {
      await _pump(tester, current: _loc('Toronto, ON', 'CA'));

      expect(find.text('Toronto, ON'), findsOneWidget); // screen is showing it
      expect(find.byTooltip('Radar'), findsNothing);
      expect(find.byIcon(Icons.radar), findsNothing);
      expect(find.text(_attribution), findsOneWidget);
    });

    _test('US location: radar shown and enabled, no attribution',
        (tester) async {
      await _pump(tester, current: _loc('Bishop, CA', 'US'));

      expect(find.text('Bishop, CA'), findsOneWidget);
      expect(find.byTooltip('Radar'), findsOneWidget);
      expect(find.byIcon(Icons.radar), findsOneWidget);
      expect(tester.widget<IconButton>(_radarButton).onPressed, isNotNull);
      expect(find.text(_attribution), findsNothing);
    });

    _test('no current location: radar shown but disabled, no attribution',
        (tester) async {
      await _pump(tester);

      expect(find.text('Open the menu to search for a location'),
          findsOneWidget);
      expect(find.byTooltip('Radar'), findsOneWidget);
      expect(tester.widget<IconButton>(_radarButton).onPressed, isNull);
      expect(find.text(_attribution), findsNothing);
    });

    _test('switching CA -> US brings the radar back and drops the attribution',
        (tester) async {
      final provider = await _pump(tester, current: _loc('Toronto, ON', 'CA'));
      expect(find.byTooltip('Radar'), findsNothing);
      expect(find.text(_attribution), findsOneWidget);

      provider.restoreLocation(_loc('Bishop, CA', 'US'), wasCurrent: true);
      await tester.pump();

      expect(find.text('Bishop, CA'), findsOneWidget);
      expect(find.byTooltip('Radar'), findsOneWidget);
      expect(tester.widget<IconButton>(_radarButton).onPressed, isNotNull);
      expect(find.text(_attribution), findsNothing);
    });

    _test('switching US -> CA hides the radar and shows the attribution',
        (tester) async {
      final provider = await _pump(tester, current: _loc('Bishop, CA', 'US'));
      expect(find.byTooltip('Radar'), findsOneWidget);
      expect(find.text(_attribution), findsNothing);

      provider.restoreLocation(_loc('Toronto, ON', 'CA'), wasCurrent: true);
      await tester.pump();

      expect(find.text('Toronto, ON'), findsOneWidget);
      expect(find.byTooltip('Radar'), findsNothing);
      expect(find.text(_attribution), findsOneWidget);
    });

    _test('the attribution appears once, not once per row or banner',
        (tester) async {
      await _pump(tester, current: _loc('Toronto, ON', 'CA'));
      // CONTRACT QUESTION: the attribution may be a RichText/link; this test
      // assumes it is a Text widget so find.text can see it.
      expect(find.text(_attribution), findsOneWidget);
      expect(find.textContaining('Open-Meteo'), findsOneWidget);
    });
  });
}
