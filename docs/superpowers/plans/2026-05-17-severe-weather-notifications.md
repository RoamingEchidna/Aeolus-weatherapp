# Severe Weather Push Notifications Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Post a grouped local push notification per pinned location when the nightly background sync finds active Extreme, Severe, or Moderate weather alerts.

**Architecture:** Add `flutter_local_notifications` as a dependency; create a `NotificationService` that owns channel setup and notification posting; wire it into the existing background worker and add a toggle to the drawer via `ForecastProvider`.

**Tech Stack:** Flutter, `flutter_local_notifications ^18.0.0`, WorkManager (existing), SharedPreferences (existing), Android only.

---

## File Map

| File | Change |
|------|--------|
| `pubspec.yaml` | Add `flutter_local_notifications` dependency |
| `android/app/src/main/AndroidManifest.xml` | Add `POST_NOTIFICATIONS` permission |
| `lib/services/notification_service.dart` | **Create** — channel init + postAlertNotification |
| `lib/main.dart` | Call `NotificationService.initialize()` at startup |
| `lib/background_worker.dart` | Call `NotificationService.postAlertNotification()` per location after save |
| `lib/providers/forecast_provider.dart` | Add `severeWeatherNotifications` bool + toggle method |
| `lib/ui/app_drawer.dart` | Add "Severe Weather Alerts" `SwitchListTile` |

---

## Task 1: Add the package and Android permission

**Files:**
- Modify: `pubspec.yaml`
- Modify: `android/app/src/main/AndroidManifest.xml`

- [ ] **Step 1: Add `flutter_local_notifications` to pubspec.yaml**

Open `pubspec.yaml`. In the `dependencies:` section, after the `workmanager` line, add:

```yaml
  flutter_local_notifications: ^18.0.0
```

The dependencies section should look like:
```yaml
dependencies:
  flutter:
    sdk: flutter
  provider: ^6.1.2
  fl_chart: ^0.68.0
  shared_preferences: ^2.3.2
  http: ^1.2.1
  intl: ^0.19.0
  flutter_svg: ^2.0.10+1
  url_launcher: ^6.3.1
  workmanager: ^0.6.0
  flutter_local_notifications: ^18.0.0
```

- [ ] **Step 2: Add POST_NOTIFICATIONS permission to AndroidManifest.xml**

Open `android/app/src/main/AndroidManifest.xml`. After the existing `RECEIVE_BOOT_COMPLETED` permission line, add:

```xml
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
```

The top of the manifest should now read:
```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
```

- [ ] **Step 3: Install the package**

Run in terminal (inside the `weather_gov` folder):
```
flutter pub get
```

Expected output: ends with `Got dependencies!` — no errors.

- [ ] **Step 4: Commit**

```bash
git add weather_gov/pubspec.yaml weather_gov/pubspec.lock weather_gov/android/app/src/main/AndroidManifest.xml
git commit -m "feat: add flutter_local_notifications package and POST_NOTIFICATIONS permission"
```

---

## Task 2: Create NotificationService

**Files:**
- Create: `weather_gov/lib/services/notification_service.dart`

This service has two jobs:
1. `initialize()` — creates the Android notification channel. Must be called once at app startup.
2. `postAlertNotification(locationName, alerts)` — filters the alert list and posts (or replaces) one notification per location.

The notification ID is derived from `locationName.hashCode.abs()` — this means the same location always produces the same ID, so Android replaces the existing notification rather than stacking a new one.

- [ ] **Step 1: Create the file**

Create `weather_gov/lib/services/notification_service.dart` with this content:

```dart
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/weather_alert.dart';

const _channelId = 'weather_alerts';
const _channelName = 'Severe Weather Alerts';

final _plugin = FlutterLocalNotificationsPlugin();

class NotificationService {
  static Future<void> initialize() async {
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(initSettings);

    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      importance: Importance.high,
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  static Future<void> postAlertNotification(
    String locationName,
    List<WeatherAlert> alerts,
  ) async {
    final now = DateTime.now();
    final active = alerts.where((a) {
      final severityMatch = a.severity == 'Extreme' ||
          a.severity == 'Severe' ||
          a.severity == 'Moderate';
      return severityMatch && a.expires.isAfter(now);
    }).toList();

    if (active.isEmpty) return;

    final count = active.length;
    final names = active.map((a) => a.event).join(', ');
    final body = '$count active ${count == 1 ? 'alert' : 'alerts'}: $names';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    final id = locationName.hashCode.abs() % 100000;
    await _plugin.show(id, locationName, body, details);
  }
}
```

- [ ] **Step 2: Verify no analysis errors**

Run:
```
flutter analyze lib/services/notification_service.dart
```

Expected: `No issues found!`

- [ ] **Step 3: Commit**

```bash
git add weather_gov/lib/services/notification_service.dart
git commit -m "feat: add NotificationService with channel init and alert notification posting"
```

---

## Task 3: Initialize NotificationService at app startup

**Files:**
- Modify: `weather_gov/lib/main.dart`

`main()` already calls `Workmanager().initialize(backgroundWorkerCallback)`. We add `NotificationService.initialize()` right after it. This ensures the Android notification channel exists before any notification is ever posted.

- [ ] **Step 1: Add the import to main.dart**

In `weather_gov/lib/main.dart`, add this import alongside the other service imports:

```dart
import 'services/notification_service.dart';
```

The import block should now include:
```dart
import 'services/nws_service.dart';
import 'services/nominatim_service.dart';
import 'services/cache_service.dart';
import 'services/usno_service.dart';
import 'services/openuv_service.dart';
import 'services/notification_service.dart';
```

- [ ] **Step 2: Call initialize() in main()**

In the `main()` function, add `await NotificationService.initialize();` on the line after the WorkManager initialization:

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Workmanager().initialize(backgroundWorkerCallback);
  await NotificationService.initialize();
  final prefs = await SharedPreferences.getInstance();
  // ... rest unchanged
```

- [ ] **Step 3: Verify no analysis errors**

```
flutter analyze lib/main.dart
```

Expected: `No issues found!`

- [ ] **Step 4: Commit**

```bash
git add weather_gov/lib/main.dart
git commit -m "feat: initialize NotificationService at app startup"
```

---

## Task 4: Add the toggle to ForecastProvider

**Files:**
- Modify: `weather_gov/lib/providers/forecast_provider.dart`

`ForecastProvider` already manages the `syncPinnedOnOpen` bool using the same pattern. We add `severeWeatherNotifications` alongside it — loaded in `_loadPreferences()`, saved in `_savePreferences()`, and toggled via a new method.

- [ ] **Step 1: Add the field**

In `forecast_provider.dart`, find the block of bool fields near line 27:

```dart
  bool syncPinnedOnOpen = false;
  bool isLoading = false;
```

Add `severeWeatherNotifications` right after `syncPinnedOnOpen`:

```dart
  bool syncPinnedOnOpen = false;
  bool severeWeatherNotifications = false;
  bool isLoading = false;
```

- [ ] **Step 2: Load the preference**

In `_loadPreferences()`, find the line that loads `syncPinnedOnOpen` (around line 93):

```dart
    syncPinnedOnOpen = _prefs.getBool('syncPinnedOnOpen') ?? false;
```

Add the new line directly after it:

```dart
    syncPinnedOnOpen = _prefs.getBool('syncPinnedOnOpen') ?? false;
    severeWeatherNotifications = _prefs.getBool('severeWeatherNotifications') ?? false;
```

- [ ] **Step 3: Save the preference**

In `_savePreferences()`, find the line that saves `syncPinnedOnOpen` (around line 114):

```dart
    _prefs.setBool('syncPinnedOnOpen', syncPinnedOnOpen);
```

Add the new line directly after it:

```dart
    _prefs.setBool('syncPinnedOnOpen', syncPinnedOnOpen);
    _prefs.setBool('severeWeatherNotifications', severeWeatherNotifications);
```

- [ ] **Step 4: Add the toggle method**

Find the `toggleSyncPinnedOnOpen` method in the file and add the new toggle method immediately after it. (Search for `toggleSyncPinnedOnOpen` to locate it.) Add:

```dart
  void toggleSevereWeatherNotifications() {
    severeWeatherNotifications = !severeWeatherNotifications;
    _savePreferences();
    notifyListeners();
  }
```

- [ ] **Step 5: Verify no analysis errors**

```
flutter analyze lib/providers/forecast_provider.dart
```

Expected: `No issues found!`

- [ ] **Step 6: Commit**

```bash
git add weather_gov/lib/providers/forecast_provider.dart
git commit -m "feat: add severeWeatherNotifications toggle to ForecastProvider"
```

---

## Task 5: Add the toggle to the drawer UI

**Files:**
- Modify: `weather_gov/lib/ui/app_drawer.dart`

The drawer's fixed bottom section currently has: Auto Sync → Dark Mode → °F/°C → 24-hour → OpenUV key. We add "Severe Weather Alerts" directly below the Auto Sync toggle, since it's related to background sync behavior.

- [ ] **Step 1: Add the SwitchListTile**

In `app_drawer.dart`, find the Auto Sync `SwitchListTile` block (starts around line 249). It ends just before the `// Dark mode toggle` comment. Insert the new tile between Auto Sync and Dark Mode:

```dart
            // Severe Weather Alerts toggle
            SwitchListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 12, right: 4),
              value: provider.severeWeatherNotifications,
              onChanged: (_) => provider.toggleSevereWeatherNotifications(),
              title: Text(
                'Severe Weather Alerts',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
```

Place this block so the order is:
1. Auto Sync toggle (existing)
2. **Severe Weather Alerts toggle** (new)
3. Dark mode toggle (existing)

- [ ] **Step 2: Verify no analysis errors**

```
flutter analyze lib/ui/app_drawer.dart
```

Expected: `No issues found!`

- [ ] **Step 3: Commit**

```bash
git add weather_gov/lib/ui/app_drawer.dart
git commit -m "feat: add Severe Weather Alerts toggle to app drawer"
```

---

## Task 6: Wire notifications into the background worker

**Files:**
- Modify: `weather_gov/lib/background_worker.dart`

The background worker already loops over pinned locations and calls `_fetchAndSave()`. After each successful save, we check the `severeWeatherNotifications` preference and — if enabled — call `NotificationService.postAlertNotification()` with the fresh alert list from the NWS response.

Note: `NotificationService.initialize()` must also be called in the background isolate before posting, because WorkManager runs in a separate isolate that does not share the app's initialized state.

- [ ] **Step 1: Add the import**

In `background_worker.dart`, add the notification service import alongside the other service imports:

```dart
import 'services/notification_service.dart';
```

The import block should include:
```dart
import 'services/background_sync_service.dart';
import 'services/cache_service.dart';
import 'services/nws_service.dart';
import 'services/usno_service.dart';
import 'services/openuv_service.dart';
import 'services/notification_service.dart';
```

- [ ] **Step 2: Initialize NotificationService in the isolate**

In `backgroundWorkerCallback`, after `WidgetsFlutterBinding.ensureInitialized();`, add the notification init call:

```dart
    WidgetsFlutterBinding.ensureInitialized();
    await NotificationService.initialize();
```

- [ ] **Step 3: Read the notifications preference**

In the body of `backgroundWorkerCallback`, after the existing `enabled` check (the `syncPinnedOnOpen` guard), add a variable to read the notifications preference:

```dart
    final notificationsEnabled = prefs.getBool('severeWeatherNotifications') ?? false;
```

Place it right after:
```dart
    final enabled = prefs.getBool('syncPinnedOnOpen') ?? false;
    if (!enabled) return Future.value(true);

    final notificationsEnabled = prefs.getBool('severeWeatherNotifications') ?? false;
```

- [ ] **Step 4: Post notifications in the location loop**

The existing loop calls `_fetchAndSave(...)` inside a try/catch. After the `_fetchAndSave` call (still inside the `try` block), add the notification post:

```dart
      try {
        await _fetchAndSave(
          loc: loc,
          cacheService: cacheService,
          nwsService: nwsService,
          usnoService: usnoService,
          openUvService: openUvService,
        );
        if (notificationsEnabled) {
          final fresh = cacheService.loadAll();
          final updated = fresh.firstWhere(
            (l) => l.displayName == loc.displayName,
            orElse: () => loc,
          );
          await NotificationService.postAlertNotification(
            loc.displayName,
            updated.cachedAlerts,
          );
        }
      } catch (_) {
        anyFailed = true;
      }
```

- [ ] **Step 5: Verify no analysis errors**

```
flutter analyze lib/background_worker.dart
```

Expected: `No issues found!`

- [ ] **Step 6: Run full analysis**

```
flutter analyze
```

Expected: `No issues found!`

- [ ] **Step 7: Commit**

```bash
git add weather_gov/lib/background_worker.dart
git commit -m "feat: post severe weather notifications from background worker"
```

---

## Task 7: Build and manual test

- [ ] **Step 1: Build a debug APK**

```
flutter build apk --debug
```

Expected: ends with `Built build/app/outputs/flutter-apk/app-debug.apk`

- [ ] **Step 2: Install on device**

```
flutter install
```

Or sideload the APK to your Pixel 6.

- [ ] **Step 3: Enable the toggle**

Open the app drawer → enable "Severe Weather Alerts". Confirm the toggle state persists after closing and reopening the app.

- [ ] **Step 4: Verify the notification channel exists**

On the Pixel 6, go to: **Settings → Apps → Aeolus → Notifications**. You should see a "Severe Weather Alerts" channel listed.

- [ ] **Step 5: Test notification (if a pinned location has active alerts)**

If any pinned location currently has Extreme/Severe/Moderate alerts visible in the app, use `adb shell` to trigger the WorkManager task immediately:

```
adb shell am broadcast -a androidx.work.diagnostics.REQUEST_DIAGNOSTICS --include-stopped-packages -p com.example.weather_gov
```

Or wait for the next nightly run. A notification should appear in the tray showing the location name and alert summary.

- [ ] **Step 6: Confirm deduplication**

Trigger the worker a second time. Confirm only one notification appears per location (no stacking).
