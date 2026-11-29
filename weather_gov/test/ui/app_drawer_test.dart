import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gov/models/saved_location.dart';
import 'package:weather_gov/providers/forecast_provider.dart';
import 'package:weather_gov/providers/settings_provider.dart';
import 'package:weather_gov/services/cache_service.dart';
import 'package:weather_gov/services/nws_service.dart';
import 'package:weather_gov/services/open_meteo_service.dart';
import 'package:weather_gov/services/openuv_service.dart';
import 'package:weather_gov/ui/app_drawer.dart';

SavedLocation _loc(String name, {bool pinned = false}) => SavedLocation(
      displayName: name,
      lat: 37.36,
      lon: -118.39,
      lastAccessed: DateTime(2026, 1, 1),
      cachedForecast: const [],
      cachedAlerts: const [],
      cacheTimestamp: DateTime(2026, 1, 1),
      isPinned: pinned,
    );

class _Harness {
  final ForecastProvider forecast;
  final SettingsProvider settings;
  _Harness(this.forecast, this.settings);
}

Future<_Harness> _pump(
  WidgetTester tester, {
  List<SavedLocation>? locations,
  Map<String, Object> prefsValues = const {},
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  SharedPreferences.setMockInitialValues(prefsValues);
  final prefs = await SharedPreferences.getInstance();
  final offline = MockClient((_) async => http.Response('', 500));
  final openUv = OpenUvService(client: offline);
  final forecast = ForecastProvider(
    nwsService: NwsService(client: offline),
    openMeteoService: OpenMeteoService(client: offline),
    nominatimService: NominatimService(client: offline),
    cacheService: CacheService(prefs),
    openUvService: openUv,
    prefs: prefs,
  );
  final settings = SettingsProvider(prefs: prefs, openUvService: openUv)
    ..init();
  final locs = locations ?? [_loc('Bishop, CA')];
  for (var i = 0; i < locs.length; i++) {
    forecast.restoreLocation(locs[i], wasCurrent: i == 0);
  }

  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: forecast),
    ],
    child: const MaterialApp(home: Scaffold(body: AppDrawer())),
  ));
  await tester.pump();
  expect(tester.takeException(), isNull);
  return _Harness(forecast, settings);
}

void main() {
  group('locations', () {
    testWidgets('swiping a location away offers Undo, which puts it back',
        (tester) async {
      final h = await _pump(tester);

      await tester.drag(find.text('Bishop, CA'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(h.forecast.savedLocations, isEmpty);
      expect(find.text('Removed Bishop, CA'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.forecast.savedLocations.single.displayName, 'Bishop, CA');
      expect(find.text('Removed Bishop, CA'), findsNothing);

      // Let the undo timer's widget tree settle before the test ends.
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('there is no close button on a location any more',
        (tester) async {
      await _pump(tester);
      expect(find.byTooltip('Remove'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
      // The pin is still there, on the right.
      expect(find.byTooltip('Pin'), findsOneWidget);
    });

    testWidgets('a short swipe does not remove the location', (tester) async {
      final h = await _pump(tester);
      await tester.drag(find.text('Bishop, CA'), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(h.forecast.savedLocations, hasLength(1));
      expect(find.text('Removed Bishop, CA'), findsNothing);
    });

    testWidgets('the pin sits to the right of the name', (tester) async {
      await _pump(tester);
      final name = tester.getTopLeft(find.text('Bishop, CA')).dx;
      final pin = tester.getTopLeft(find.byTooltip('Pin')).dx;
      expect(pin, greaterThan(name));
    });

    testWidgets('only the current location is marked, with a heading above',
        (tester) async {
      await _pump(tester, locations: [_loc('Bishop, CA'), _loc('Toronto, ON')]);
      expect(find.text('LOCATIONS'), findsOneWidget);
      final tiles = tester
          .widgetList<ListTile>(find.widgetWithText(ListTile, 'Bishop, CA'))
          .toList();
      expect(tiles.single.selected, isTrue);
      final other = tester
          .widgetList<ListTile>(find.widgetWithText(ListTile, 'Toronto, ON'))
          .single;
      expect(other.selected, isFalse);
      expect(find.text('Past Locations'), findsNothing);
    });

    testWidgets('tapping the pin pins the location', (tester) async {
      final h = await _pump(tester);
      await tester.tap(find.byTooltip('Pin'));
      await tester.pump();
      expect(h.forecast.savedLocations.single.isPinned, isTrue);
      expect(find.byTooltip('Unpin'), findsOneWidget);
    });
  });

  group('chart rows', () {
    testWidgets('no drag handles and no hint texts', (tester) async {
      await _pump(tester);
      expect(find.byIcon(Icons.drag_handle), findsNothing);
      expect(find.byIcon(Icons.drag_indicator), findsNothing);
      expect(find.textContaining('swipe left to remove'), findsNothing);
      expect(find.textContaining('drag'), findsNothing);
      expect(find.textContaining('reorder'), findsNothing);
      // The rows themselves are still there.
      expect(find.text('Temperature'), findsOneWidget);
      expect(find.text('Golden/Blue Hour'), findsOneWidget);
      expect(find.text('CHART ROWS'), findsOneWidget);
    });

    testWidgets('long-pressing anywhere on a row and dragging reorders it',
        (tester) async {
      final h = await _pump(tester);
      final before = List<String>.from(h.settings.rowOrder);
      expect(before.first, 'Temperature');

      // Grab the middle of the row (the text), not any handle.
      final gesture =
          await tester.startGesture(tester.getCenter(find.text('Temperature')));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 130));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(h.settings.rowOrder, isNot(before));
      expect(h.settings.rowOrder.first, isNot('Temperature'));
      expect(h.settings.rowOrder.toSet(), before.toSet());
    });

    testWidgets('a quick drag on a row does not reorder it', (tester) async {
      final h = await _pump(tester);
      final before = List<String>.from(h.settings.rowOrder);
      await tester.drag(find.text('Temperature'), const Offset(0, 130));
      await tester.pumpAndSettle();
      expect(h.settings.rowOrder, before);
    });

    testWidgets('tapping a row switch still toggles it', (tester) async {
      final h = await _pump(tester);
      final was = h.settings.visibleRows['Solar'] ?? true;
      await tester.tap(find.widgetWithText(SwitchListTile, 'Solar'));
      await tester.pump();
      expect(h.settings.visibleRows['Solar'] ?? true, !was);
    });
  });

  group('settings', () {
    Offset topLeft(WidgetTester t, String text) =>
        t.getTopLeft(find.descendant(
            of: find.byType(SegmentedButton<int>), matching: find.text(text)));

    testWidgets('your usual choice is always on the right', (tester) async {
      await _pump(tester);
      expect(topLeft(tester, '°C · km/h').dx,
          lessThan(topLeft(tester, '°F · mph').dx));
      expect(topLeft(tester, '12-hour').dx,
          lessThan(topLeft(tester, '24-hour').dx));
      expect(topLeft(tester, 'Light').dx, lessThan(topLeft(tester, 'Dark').dx));
    });

    testWidgets('choices change the settings', (tester) async {
      final h = await _pump(tester);
      expect(h.settings.useMetric, isFalse);
      await tester.tap(find.text('°C · km/h'));
      await tester.pump();
      expect(h.settings.useMetric, isTrue);
      await tester.tap(find.text('°F · mph'));
      await tester.pump();
      expect(h.settings.useMetric, isFalse);

      expect(h.settings.use24Hour, isFalse);
      await tester.tap(find.text('24-hour'));
      await tester.pump();
      expect(h.settings.use24Hour, isTrue);

      expect(h.settings.isDarkMode, isFalse);
      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(h.settings.isDarkMode, isTrue);
    });

    testWidgets('tapping the choice already selected changes nothing',
        (tester) async {
      final h = await _pump(tester);
      await tester.tap(find.text('°F · mph'));
      await tester.pump();
      expect(h.settings.useMetric, isFalse);
    });

    testWidgets('the units row has no explanatory text and nothing overflows',
        (tester) async {
      await _pump(tester);
      expect(find.text('Temperature and wind'), findsNothing);
      expect(find.text('mp/h'), findsNothing);
      expect(find.textContaining('mp/h'), findsNothing);
      expect(find.text('°F · mph'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('all two-choice controls are the same size', (tester) async {
      await _pump(tester);
      final sizes = tester
          .widgetList(find.byType(SegmentedButton<int>))
          .map((w) => tester.getSize(find.byWidget(w)))
          .toList();
      expect(sizes, hasLength(3));
      expect(sizes.toSet(), hasLength(1));
    });

    testWidgets('all switches are the same size', (tester) async {
      await _pump(tester);
      final switches = find.byType(Switch);
      expect(switches, findsWidgets);
      final sizes = tester
          .widgetList(switches)
          .map((w) => tester.getSize(find.byWidget(w)))
          .toSet();
      expect(sizes, hasLength(1));
    });

    testWidgets('the sync button says what it does', (tester) async {
      await _pump(tester);
      expect(find.text('Refresh pinned locations'), findsOneWidget);
      expect(find.text('Sync pinned now'), findsNothing);
      expect(find.text('Sync now'), findsNothing);
    });

    testWidgets('the sync button gets all the room the row has', (tester) async {
      await _pump(tester);
      final button = tester.getSize(find.ancestor(
          of: find.text('Refresh pinned locations'),
          matching: find.byType(TextButton)));
      // The drawer is 304 wide and the row has 8 of padding each side. The
      // chevron takes its own 48; the button must get the rest, not half of
      // it (that split is what cut the label off before: about 120).
      expect(button.width, greaterThanOrEqualTo(230));
    });

    testWidgets('Auto Sync, its button and the alerts line start at the same x',
        (tester) async {
      await _pump(tester);
      final auto = tester.getTopLeft(find.text('Auto Sync')).dx;
      final refresh =
          tester.getTopLeft(find.text('Refresh pinned locations')).dx;
      final alerts = tester.getTopLeft(find.text('Severe Weather Alerts')).dx;
      expect(refresh, closeTo(auto, 0.5));
      expect(alerts, closeTo(auto, 0.5));
    });

    testWidgets('the sync button works for pinned locations only',
        (tester) async {
      final h = await _pump(tester, locations: [_loc('Bishop, CA')]);
      final disabled = tester.widget<TextButton>(find.ancestor(
          of: find.text('Refresh pinned locations'),
          matching: find.byType(TextButton)));
      expect(disabled.onPressed, isNull);

      h.forecast.pinLocation('Bishop, CA');
      await tester.pump();
      final enabled = tester.widget<TextButton>(find.ancestor(
          of: find.text('Refresh pinned locations'),
          matching: find.byType(TextButton)));
      expect(enabled.onPressed, isNotNull);
    });

    testWidgets('sync diagnostics are hidden until Details is opened',
        (tester) async {
      await _pump(tester);
      expect(find.textContaining('Last attempt'), findsNothing);
      await tester.tap(find.byTooltip('Sync details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Last attempt'), findsOneWidget);
      await tester.tap(find.byTooltip('Sync details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Last attempt'), findsNothing);
    });

    testWidgets('alerts explain why they are off, then work', (tester) async {
      final h = await _pump(tester);
      expect(find.text('Needs Auto Sync turned on'), findsOneWidget);
      final tile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Severe Weather Alerts'));
      expect(tile.onChanged, isNull);

      h.settings.toggleSyncPinnedOnOpen();
      await tester.pump();
      expect(find.text('Needs Auto Sync turned on'), findsNothing);
      expect(find.text('Notify me about warnings'), findsOneWidget);
      final on = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Severe Weather Alerts'));
      expect(on.onChanged, isNotNull);
    });

    testWidgets('Auto Sync shows the next sync time, not debug lines',
        (tester) async {
      final h = await _pump(tester);
      expect(find.text('Off'), findsOneWidget);
      h.settings.toggleSyncPinnedOnOpen();
      await tester.pump();
      expect(find.textContaining('Next sync:'), findsOneWidget);
      expect(find.textContaining('Last attempt'), findsNothing);
    });

    testWidgets('sections run in priority order: locations, rows, settings',
        (tester) async {
      await _pump(tester);
      final loc = tester.getTopLeft(find.text('LOCATIONS')).dy;
      final rows = tester.getTopLeft(find.text('CHART ROWS')).dy;
      final settings = tester.getTopLeft(find.text('SETTINGS')).dy;
      expect(loc, lessThan(rows));
      expect(rows, lessThan(settings));
    });

    testWidgets('the OpenUV row only shows while no key is set',
        (tester) async {
      await _pump(tester);
      expect(find.text('OpenUV API key'), findsOneWidget);
    });
  });

  group('alignment', () {
    testWidgets('every title and heading starts on the same left edge',
        (tester) async {
      await _pump(tester, locations: [_loc('Bishop, CA', pinned: true)]);
      double left(String t) => tester.getTopLeft(find.text(t)).dx;
      final edge = left('LOCATIONS');
      for (final t in [
        'Bishop, CA',
        'CHART ROWS',
        'Temperature',
        'Golden/Blue Hour',
        'SETTINGS',
        'Units',
        'Time',
        'Theme',
        'Auto Sync',
        'Refresh pinned locations',
        'Severe Weather Alerts',
        'OpenUV API key',
      ]) {
        expect(left(t), closeTo(edge, 0.5), reason: '"$t" is off the edge');
      }
      // The search box lines up with them too.
      expect(tester.getTopLeft(find.byType(TextField)).dx, closeTo(edge, 0.5));
    });

    testWidgets('every control ends on the same right edge', (tester) async {
      await _pump(tester, locations: [_loc('Bishop, CA', pinned: true)]);
      final edge = tester.getTopRight(find.byType(SegmentedButton<int>).first).dx;
      // Switch widgets are 4px wider than their visible track.
      for (final sw in tester.widgetList(find.byType(Switch))) {
        expect(tester.getTopRight(find.byWidget(sw)).dx - 4, closeTo(edge, 0.5));
      }
      for (final seg in tester.widgetList(find.byType(SegmentedButton<int>))) {
        expect(tester.getTopRight(find.byWidget(seg)).dx, closeTo(edge, 0.5));
      }
      expect(tester.getTopRight(find.byType(TextField)).dx, closeTo(edge, 0.5));
      // Icons with a glyph on the right: pin, details chevron, key.
      expect(tester.getTopRight(find.byIcon(Icons.push_pin)).dx,
          closeTo(edge, 2.5));
      expect(tester.getTopRight(find.byIcon(Icons.expand_more)).dx,
          closeTo(edge, 0.5));
      expect(tester.getTopRight(find.byIcon(Icons.vpn_key_outlined)).dx,
          closeTo(edge, 0.5));
    });

    testWidgets('the current-location dot sits in the margin, left of the names',
        (tester) async {
      await _pump(tester);
      // The dot must not push the name: it is already checked to start at the
      // shared left edge above. Here: the dot is left of that edge.
      final dots = find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).shape == BoxShape.circle);
      expect(dots, findsOneWidget);
      expect(tester.getTopRight(dots).dx,
          lessThanOrEqualTo(tester.getTopLeft(find.text('Bishop, CA')).dx));
    });
  });

  testWidgets('the whole drawer scrolls, so small screens can reach settings',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final offline = MockClient((_) async => http.Response('', 500));
    final openUv = OpenUvService(client: offline);
    final forecast = ForecastProvider(
      nwsService: NwsService(client: offline),
      openMeteoService: OpenMeteoService(client: offline),
      nominatimService: NominatimService(client: offline),
      cacheService: CacheService(prefs),
      openUvService: openUv,
      prefs: prefs,
    );
    forecast.restoreLocation(_loc('Bishop, CA'), wasCurrent: true);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => SettingsProvider(prefs: prefs, openUvService: openUv)),
        ChangeNotifierProvider.value(value: forecast),
      ],
      child: const MaterialApp(home: Scaffold(body: AppDrawer())),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Theme'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Theme'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
