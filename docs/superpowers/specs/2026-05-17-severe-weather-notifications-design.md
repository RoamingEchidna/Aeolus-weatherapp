# Severe Weather Push Notifications — Design Spec
_2026-05-17_

## Overview

When the nightly background sync runs for pinned locations, the app will post a local push notification for any location that has active severe weather alerts. Notifications are grouped per location and replace themselves on repeat runs rather than stacking.

---

## Package

Add `flutter_local_notifications` to `pubspec.yaml`.

No other new packages are needed.

---

## Notification Behavior

- **Scope:** Pinned locations only. Non-pinned locations are ignored.
- **Trigger:** Only fires during the background WorkManager task (`background_worker.dart`), never during foreground app use.
- **Severity filter:** Only alerts with severity `Extreme`, `Severe`, or `Moderate` are considered. `Minor` alerts are ignored.
- **Expiry filter:** Alerts whose `expires` timestamp is in the past at the time of the sync are skipped.
- **Deduplication:** Each location gets one notification, identified by a stable integer derived from the location's `displayName` (using `hashCode`). If the same location already has a notification in the tray, Android replaces it silently.
- **Content format:**
  - Title: location `displayName` (e.g. `Bishop, CA`)
  - Body: `N active alerts: Alert Type 1, Alert Type 2` (e.g. `2 active alerts: Severe Thunderstorm Warning, Wind Advisory`)
- **No notification posted** if a location has zero qualifying alerts after filtering.

---

## Android Notification Channel

- Channel ID: `weather_alerts`
- Channel name: `Severe Weather Alerts`
- Importance: High (shows as heads-up notification)
- Created once at app startup via `NotificationService.initialize()`.

---

## New File: `lib/services/notification_service.dart`

A standalone service class with two public methods:

### `static Future<void> initialize()`
- Creates the `flutter_local_notifications` plugin instance.
- Registers the `weather_alerts` Android notification channel.
- Called from `main.dart` at startup, alongside `WorkManager().initialize()`.

### `static Future<void> postAlertNotification(String locationName, List<WeatherAlert> alerts)`
- Filters `alerts` to those with severity `Extreme`, `Severe`, or `Moderate` and `expires` after `DateTime.now()`.
- If no alerts remain after filtering, returns without posting.
- Derives a stable notification ID from `locationName.hashCode.abs()`.
- Posts (or replaces) one notification with title = `locationName` and body = `"N active alerts: ..."`.

---

## Changes to `lib/background_worker.dart`

After saving updated data for each pinned location, check the `severeWeatherNotifications` preference key. If `true`, call `NotificationService.postAlertNotification(loc.displayName, result.alerts)`.

The notification check and post happens per-location inside the existing loop, after `_fetchAndSave` completes successfully.

---

## Changes to `lib/ui/app_drawer.dart`

Add a "Severe Weather Alerts" toggle below the existing "Auto Sync" toggle. Reads/writes `SharedPreferences` key `severeWeatherNotifications` (bool, default `false`). Toggle is independent of the Auto Sync toggle — either can be on without the other, though notifications only fire during background sync.

---

## Changes to `lib/main.dart`

Call `NotificationService.initialize()` at startup, alongside the existing `WorkManager().initialize()` call.

---

## Android Manifest

Add the `POST_NOTIFICATIONS` permission to `AndroidManifest.xml`. On Android 13+, this triggers a runtime permission prompt the first time a notification is posted. `flutter_local_notifications` handles requesting this automatically on first use.

---

## What Is Not In Scope

- No notification when the app is open (foreground).
- No per-alert-type filtering or user customization of which alert types trigger notifications.
- No notification history or in-app log of past notifications.
- No iOS support.
