# TODO


## Things to Add

### Responsive Layout
- [ ] Re-formulate page layout to be percentage-based for support across different screen sizes and horizontal/landscape view

### Branding
- [x] Rename app to "Aeolus" — update name, logo, and branding throughout

### New Data & Metrics
- [x] Add UV index display
- [x] Add moon phase display
- [x] Add separate toggles for sun and moon (currently combined)
- [x] Add 1 extra day of history data to graphs

### Time & Location Display
- [x] Show local timezone for each location
- [x] Show clock and timezone label next to place title
- [x] Add am/pm vs 24-hour (00:00) toggle in settings menu

### Search
- [x] Show search suggestions when user types a location

### Chart Interaction & Graphics
- [x] Let user zoom chart horizontally via pinch gesture (change x-axis scale)
- [x] Auto-scroll graphs when cursor is dragged toward the edge of the screen
- [x] Make the whole screen scrollable vertically for different phone sizes
- [x] Smoothing algorithm is funky — graphing errors on curves
- [x] Change Humidity color to dirty orange 
- [x] Conditions graph/row?

### Settings & Menu
- [x] Make menu toggles reorderable by the user
- [ ] Add color scheme options

### Sync
- [x] Decide: should autosync fetch new data on a daily schedule? (yes — nightly WorkManager sync)

### Future / Exploratory
- [X] fix yellow navbar centering on open
- [x] push notif for severe weather
- [x] Radar — investigate NWS radar API options (see: https://www.weather.gov/documentation/services-web-api, radar options at the bottom)
- [ ] Canada weather support (design spec: docs/superpowers/specs/2026-07-26-canada-weather-support-design.md)
- [x] Replace USNO API with offline sun/moon calculation; add Golden/Blue Hour row (GitHub issue #1) — code and tests done; still to check on the phone

### Bugs
- [x] Truckee ca, astronomical data
- [x] noahs issues with text size changing whats viewable
- [x] when updating location, cursor should snap to now
- [x] center times and days to bars 
- [x] dark mode doesn't swap label
- [x] zoom messes with cursor
- [x] added openuv key prompt
- [x] metric/imperial?
- [x] solar/lunar no frame
- [x] swap toggle for F/C