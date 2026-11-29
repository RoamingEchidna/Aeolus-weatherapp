import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/saved_location.dart';
import '../providers/forecast_provider.dart';
import '../providers/settings_provider.dart';

class AppDrawer extends StatefulWidget {
  const AppDrawer({super.key});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  final _searchController = TextEditingController();
  List<SuggestionResult> _suggestions = [];
  Timer? _debounce;
  SavedLocation? _removed;
  bool _removedWasCurrent = false;
  Timer? _undoTimer;
  bool _showSyncDetails = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    // Diagnostic keys are written by the background isolate, so re-read
    // them from disk whenever the drawer opens rather than trusting
    // whatever was cached in memory at app launch.
    context.read<SettingsProvider>().refreshSyncDiagnostics();
  }

  String _formatSyncDiagTime(String? iso) {
    if (iso == null) return 'never';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return 'never';
    return DateFormat('MMM d, h:mm a').format(dt);
  }

  void _showBatteryOptimizationDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keep background sync reliable'),
        content: const Text(
          "Android's battery optimization can delay or block nightly "
          "background syncs on some phones. For sync to run reliably, set "
          "Aeolus's battery setting to Unrestricted.\n\n"
          'You can change this anytime in Settings → Apps → Aeolus → Battery.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openBatterySettings();
            },
            child: const Text('Open Battery Settings'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBatterySettings() async {
    const pkg = 'com.weathergov.weather_gov';
    // Deep-links straight to the app's Battery settings page on stock
    // Android; falls back to the general App Info page if unsupported.
    final primary = Uri.parse(
        'intent:package:$pkg#Intent;action=android.settings.APP_BATTERY_SETTINGS;end');
    final fallback = Uri.parse(
        'intent:package:$pkg#Intent;action=android.settings.APPLICATION_DETAILS_SETTINGS;end');
    try {
      final opened =
          await launchUrl(primary, mode: LaunchMode.externalApplication);
      if (opened) return;
    } catch (_) {}
    try {
      await launchUrl(fallback, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _removeLocation(ForecastProvider provider, SavedLocation loc) {
    _undoTimer?.cancel();
    setState(() {
      _removed = loc;
      _removedWasCurrent =
          loc.displayName == provider.currentLocation?.displayName;
    });
    provider.deleteLocation(loc.displayName);
    _undoTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _removed = null);
    });
  }

  void _undoRemove(ForecastProvider provider) {
    final loc = _removed;
    if (loc == null) return;
    _undoTimer?.cancel();
    provider.restoreLocation(loc, wasCurrent: _removedWasCurrent);
    setState(() => _removed = null);
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    final query = _searchController.text.trim();
    if (query.length < 2) {
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final provider = context.read<ForecastProvider>();
      final results = await provider.getSuggestions(query);
      if (mounted) setState(() => _suggestions = results);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _suggestions = []);
  }

  void _showApiKeyDialog(BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(text: settings.openUvApiKey ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('OpenUV API Key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                hintText: 'Paste your key here',
              ),
              autocorrect: false,
              enableSuggestions: false,
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => launchUrl(
                Uri.parse('https://www.openuv.io/'),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(
                'Get an API key at openuv.io to display UV Index',
                style: TextStyle(
                  color: Theme.of(ctx).colorScheme.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              settings.setOpenUvApiKey(controller.text);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _onSearch(BuildContext context, ForecastProvider provider) {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    Navigator.pop(context);
    provider.searchLocation(query);
    _searchController.clear();
  }

  // One spacing scale for the whole drawer.
  static const double _gap = 8;
  static const double _pad = 16;

  // A Switch is 4px wider than its visible track on each side, so 12 here puts
  // the track's right edge on the same 16 gutter as the choice controls.
  static const EdgeInsets _switchPadding =
      EdgeInsets.only(left: _pad, right: 12);

  // Every two-choice control is exactly this wide.
  static const double _choiceWidth = 176;

  Duration _anim(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200);

  Widget _heading(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_pad, 20, _pad, 4),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: theme.colorScheme.onSurface.withAlpha(170),
        ),
      ),
    );
  }

  /// A two-choice control. Every one is the same size, and the choice you use
  /// most sits on the right.
  Widget _choiceRow(
    BuildContext context, {
    required String label,
    required List<String> options,
    required int selected,
    required ValueChanged<int> onSelected,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _pad, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          SizedBox(
            width: _choiceWidth,
            height: 40,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (var i = 0; i < options.length; i++)
                  ButtonSegment<int>(
                    value: i,
                    label: Text(options[i],
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade),
                  ),
              ],
              selected: {selected},
              onSelectionChanged: (s) {
                if (s.first != selected) onSelected(s.first);
              },
              style: const ButtonStyle(
                visualDensity: VisualDensity(horizontal: -2, vertical: -1),
                padding:
                    WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationTile(
      BuildContext context, ForecastProvider provider, SavedLocation loc) {
    final theme = Theme.of(context);
    final isCurrent = loc.displayName == provider.currentLocation?.displayName;
    return Dismissible(
      key: ValueKey('loc:${loc.displayName}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: theme.colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Remove',
                style: TextStyle(
                    color: theme.colorScheme.onError,
                    fontWeight: FontWeight.w500)),
            const SizedBox(width: 6),
            Icon(Icons.delete_outline, color: theme.colorScheme.onError),
          ],
        ),
      ),
      onDismissed: (_) => _removeLocation(provider, loc),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          ListTile(
            selected: isCurrent,
            selectedTileColor: theme.colorScheme.primary.withAlpha(36),
            // Same 16 left edge as every other title; the pin glyph ends at
            // the same right edge as the switches and choice controls.
            contentPadding: const EdgeInsets.only(left: _pad, right: 2),
            title: Text(
              loc.displayName,
              style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400),
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: loc.isPinned ? 'Unpin' : 'Pin',
              onPressed: () => provider.pinLocation(loc.displayName),
              icon: Icon(
                loc.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 20,
              ),
            ),
            onTap: () {
              Navigator.pop(context);
              provider.selectLocation(loc);
            },
          ),
          // A dot in the left margin marks the location you're looking at.
          if (isCurrent)
            IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _nextSyncLine(SettingsProvider settings) {
    final iso = settings.nextSyncScheduledFor;
    final dt = iso == null ? null : DateTime.tryParse(iso);
    if (dt == null) return 'Next sync: not scheduled yet';
    final fmt =
        DateFormat(settings.use24Hour ? 'MMM d, HH:mm' : 'MMM d, h:mm a');
    return 'Next sync: ${fmt.format(dt)}';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ForecastProvider>();
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final anim = _anim(context);

    return Drawer(
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Search
              Padding(
                padding: const EdgeInsets.fromLTRB(_pad, _pad, _pad, _gap),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search location...',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: _clearSearch,
                          )
                        : null,
                  ),
                  onSubmitted: (_) => _onSearch(context, provider),
                  textInputAction: TextInputAction.search,
                ),
              ),

              // Suggestions ease in and out instead of popping.
              AnimatedSize(
                duration: anim,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _suggestions.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(_pad, 0, _pad, _gap),
                        child: Material(
                          elevation: 2,
                          borderRadius: BorderRadius.circular(4),
                          child: Column(
                            children: _suggestions
                                .map((s) => ListTile(
                                      dense: true,
                                      leading: const Icon(
                                          Icons.location_on_outlined,
                                          size: 18),
                                      title: Text(s.shortName,
                                          style: theme.textTheme.bodyMedium),
                                      onTap: () {
                                        _clearSearch();
                                        Navigator.pop(context);
                                        provider.selectSuggestion(s);
                                      },
                                    ))
                                .toList(),
                          ),
                        ),
                      ),
              ),

              // Locations: the thing you use most, so it comes first.
              if (provider.savedLocations.isNotEmpty) ...[
                _heading(context, 'Locations'),
                for (final loc in provider.savedLocations)
                  _locationTile(context, provider, loc),
              ],

              // Undo for the last removal; outside the list above so it
              // still shows after removing the only location.
              AnimatedSize(
                duration: anim,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _removed == null
                    ? const SizedBox(width: double.infinity)
                    : Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        padding: const EdgeInsets.only(left: _pad, right: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Removed ${_removed!.displayName}',
                                style: theme.textTheme.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            TextButton(
                              onPressed: () => _undoRemove(provider),
                              child: const Text('Undo'),
                            ),
                          ],
                        ),
                      ),
              ),

              // Chart rows: long-press anywhere on a row to reorder it.
              _heading(context, 'Chart rows'),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                buildDefaultDragHandles: false,
                onReorder: settings.reorderRow,
                children: [
                  for (var i = 0; i < settings.rowOrder.length; i++)
                    ReorderableDelayedDragStartListener(
                      key: ValueKey(settings.rowOrder[i]),
                      index: i,
                      child: SwitchListTile(
                        title: Text(settings.rowOrder[i],
                            style: theme.textTheme.bodyMedium),
                        value:
                            settings.visibleRows[settings.rowOrder[i]] ?? true,
                        onChanged: (_) =>
                            settings.toggleRow(settings.rowOrder[i]),
                        contentPadding: _switchPadding,
                      ),
                    ),
                ],
              ),

              // Settings
              _heading(context, 'Settings'),
              // The option you use most is always on the right.
              _choiceRow(
                context,
                label: 'Units',
                options: const ['°C · km/h', '°F · mph'],
                selected: settings.useMetric ? 0 : 1,
                onSelected: (_) => settings.toggleMetric(),
              ),
              _choiceRow(
                context,
                label: 'Time',
                options: const ['12-hour', '24-hour'],
                selected: settings.use24Hour ? 1 : 0,
                onSelected: (_) => settings.toggle24Hour(),
              ),
              _choiceRow(
                context,
                label: 'Theme',
                options: const ['Light', 'Dark'],
                selected: settings.isDarkMode ? 1 : 0,
                onSelected: (_) => settings.toggleDarkMode(),
              ),
              const Divider(height: 24),

              // Auto Sync
              SwitchListTile(
                contentPadding: _switchPadding,
                value: settings.syncPinnedOnOpen,
                onChanged: (_) {
                  final turningOn = !settings.syncPinnedOnOpen;
                  settings.toggleSyncPinnedOnOpen();
                  if (turningOn && settings.shouldShowBatteryWarning) {
                    settings.recordBatteryWarningShown();
                    _showBatteryOptimizationDialog(context);
                  }
                },
                title: Text('Auto Sync', style: theme.textTheme.bodyMedium),
                subtitle: Text(
                  settings.syncPinnedOnOpen ? _nextSyncLine(settings) : 'Off',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Padding(
                // 4 here + 12 inside the button = the same 16 as the titles.
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        // Icon on the right so the words line up with the
                        // titles above and below.
                        iconAlignment: IconAlignment.end,
                        onPressed: provider.isLoading ||
                                !provider.savedLocations.any((l) => l.isPinned)
                            ? null
                            : () {
                                Navigator.pop(context);
                                provider.refreshPinnedLocations();
                              },
                        icon: provider.isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync, size: 18),
                        label: const Text(
                          'Refresh pinned locations',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    // Just a chevron, so the button label above always has
                    // room and never gets cut off.
                    IconButton(
                      tooltip: 'Sync details',
                      onPressed: () =>
                          setState(() => _showSyncDetails = !_showSyncDetails),
                      color: theme.colorScheme.onSurface.withAlpha(170),
                      icon: AnimatedRotation(
                        turns: _showSyncDetails ? 0.5 : 0,
                        duration: anim,
                        curve: Curves.easeOutCubic,
                        child: const Icon(Icons.expand_more),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSize(
                duration: anim,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _showSyncDetails
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(_pad, 0, _pad, 8),
                        child: Text(
                          'Last attempt: ${_formatSyncDiagTime(settings.lastSyncAttemptAt)}'
                          ' (${settings.lastSyncResult ?? "pending"})\n'
                          'Next scheduled: ${_formatSyncDiagTime(settings.nextSyncScheduledFor)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),

              // Severe Weather Alerts (requires Auto Sync)
              SwitchListTile(
                contentPadding: _switchPadding,
                value: settings.severeWeatherNotifications,
                onChanged: settings.syncPinnedOnOpen
                    ? (_) async {
                        if (!settings.severeWeatherNotifications) {
                          await FlutterLocalNotificationsPlugin()
                              .resolvePlatformSpecificImplementation<
                                  AndroidFlutterLocalNotificationsPlugin>()
                              ?.requestNotificationsPermission();
                        }
                        settings.toggleSevereWeatherNotifications();
                      }
                    : null,
                title: Text('Severe Weather Alerts',
                    style: theme.textTheme.bodyMedium),
                subtitle: Text(
                  settings.syncPinnedOnOpen
                      ? 'Notify me about warnings'
                      : 'Needs Auto Sync turned on',
                  style: theme.textTheme.bodySmall,
                ),
              ),

              // OpenUV API key — only shown when no key has been set
              if (settings.openUvApiKey == null) ...[
                const Divider(height: 24),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: _pad),
                  trailing: const Icon(Icons.vpn_key_outlined),
                  title:
                      Text('OpenUV API key', style: theme.textTheme.bodyMedium),
                  subtitle: Text('Needed for the UV index',
                      style: theme.textTheme.bodySmall),
                  onTap: () => _showApiKeyDialog(context, settings),
                ),
              ],
              const SizedBox(height: _pad),
            ],
          ),
        ),
      ),
    );
  }
}
