import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';
import 'constants.dart';
import 'providers/forecast_provider.dart';
import 'providers/settings_provider.dart';
import 'services/nws_service.dart';
import 'services/open_meteo_service.dart';
import 'services/cache_service.dart';
import 'services/openuv_service.dart';
import 'services/notification_service.dart';
import 'ui/chart_screen.dart';
import 'background_worker.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Workmanager().initialize(backgroundWorkerCallback);
  await NotificationService.initialize();
  final prefs = await SharedPreferences.getInstance();
  final client = http.Client();

  final openUvService = OpenUvService(client: client);

  // Settings first: it loads the saved OpenUV key into the shared service.
  final settings = SettingsProvider(prefs: prefs, openUvService: openUvService)
    ..init();
  final forecast = ForecastProvider(
    nwsService: NwsService(client: client),
    openMeteoService: OpenMeteoService(client: client),
    nominatimService: NominatimService(client: client),
    cacheService: CacheService(prefs),
    openUvService: openUvService,
    prefs: prefs,
  );
  await forecast.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: forecast),
      ],
      child: const WeatherApp(),
    ),
  );
}

class WeatherApp extends StatelessWidget {
  const WeatherApp({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = context.select<SettingsProvider, bool>((s) => s.isDarkMode);
    return MaterialApp(
      title: 'Weather Forecast',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.light,
        ).copyWith(
          surface: kLightSurface,
          surfaceContainerHighest: kLightSurfaceContainerHighest,
          outline: kLightOutline,
          onSurface: kLightOnSurface,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.dark,
        ).copyWith(
          surface: kDarkSurface,
          surfaceContainerHighest: kDarkSurfaceContainerHighest,
          outline: kDarkOutline,
          onSurface: kDarkOnSurface,
        ),
        useMaterial3: true,
      ),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      home: const ChartScreen(),
    );
  }
}
