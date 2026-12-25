# GuardRails Android app (Flutter)

Dark trading terminal for GuardRails: accounts & stats, live chart with
draggable Entry / SL / TP lines, market/limit/stop orders, positions, history
and copy trading. Built with Flutter (Dart 3, `provider`), Android minSdk 24.

## Build

Requirements: Flutter 3.50.x (stable channel), JDK 21 (or 17), Android SDK 36.

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
# -> build/app/outputs/flutter-apk/app-debug.apk
```

CI builds the debug APK on every push touching `app/**`:
`.github/workflows/build-android.yml` uploads the artifact
`guardrails-android-apk`.

## Sign-in

Discord OAuth2 + PKCE through the GuardRails backend. Nothing is hard-coded in
the app except the default server `https://guardrails.example.com`; the
server URL can be changed from the login screen.

Backend endpoints used:

| Endpoint | Purpose |
| --- | --- |
| `GET /api/mobile/auth/config` | whether Discord login is configured, deep-link scheme |
| `GET /api/mobile/auth/discord/login?app=1&scheme=<scheme>` | starts the browser OAuth flow |
| `GET /api/mobile/auth/discord/callback` | Discord redirect target; allowlist check; redirects to `<scheme>://auth?ticket=...` |
| `POST /api/mobile/auth/exchange` | single-use ticket → 30-day HMAC session token |
| `GET /api/mobile/me` | signed-in user (or legacy token) |
| `POST /api/mobile/logout` | informational; tokens are stateless until expiry |

The Android manifest registers the deep-link intent filter for
`guardrails://auth` (configurable via `MOBILE_OAUTH_APP_SCHEME`; add a second
`<data>` entry if you change it and rebuild).

If the server does not have Discord login configured yet, the login screen
explains which environment variables are missing (see `.env.example`:
`MOBILE_DISCORD_CLIENT_ID`, `MOBILE_DISCORD_CLIENT_SECRET`,
`MOBILE_DISCORD_REDIRECT_URI`, `MOBILE_DISCORD_ALLOWED_USERS`,
`MOBILE_SESSION_SECRET`, `PUBLIC_BASE_URL`, `MOBILE_OAUTH_APP_SCHEME`).

## Chart gestures

- **Pan**: drag horizontally/vertically (vertical drag scales the price range
  around the centre of the plot).
- **Zoom**: pinch, or mouse-wheel scroll on desktop/emulator.
- **Crosshair**: tap the chart; drag the finger/mouse to scrub; release or tap
  again to hide.
- **Place an order**: pick one of the six order types under the chart
  (`Buy/Sell Limit`, `Buy/Sell Stop`, `Buy/Sell Market`). Entry, SL and TP lines
  are drawn on the chart and mirrored in the order dock.
- **Adjust lines**: drag Entry, SL or TP anywhere along the line or from the
  round handle on the right edge of the plot (no need to hit the thin line
  exactly — the nearest line within 30 px captures the drag from the moment
  the finger lands). Dragging is clamped to the valid side of Entry (with a
  minimum 5-point gap). Market entries track live bid/ask and are not
  draggable; only SL/TP move.
- **No scroll fighting**: on phones the chart workspace fills the screen and
  never scrolls as a page, so every drag on the plot pans the chart or moves a
  line. On short/landscape layouts where the page can scroll, touching the
  chart freezes page scrolling until the finger lifts.
- **Take profit (3.25R default)**: TP follows `entry ± 3.25 × risk`
  automatically while `TP auto` is shown. As soon as TP is dragged or typed it
  becomes `TP manual` and stops following — drag it back, double-tap the TP
  line on the chart, or tap **Reset 3.25R** to restore the automatic target.
- **Order ticket**: **Review & place** opens a sheet with editable Entry / SL /
  TP fields (synced with the lines), risk %, R:R and points, then a final
  confirmation dialog before the order is sent. Read-only, blocked and
  market-closed accounts are disabled with an explanation.

## Security

- Session token and PIN hash live in `flutter_secure_storage` (Android
  Keystore). The PIN is stored as `salt:SHA-256(salt + pin)`, never in plain
  text.
- App lock: 4–6 digit PIN, optional biometrics through `local_auth`
  (fingerprint/face). Ask on cold start, optional *Lock on resume*. The lock is
  offered once after the first sign-in and can be enabled/disabled/changed in
  Settings. Forgetting the PIN requires signing out (session stays on the
  device until you sign out or it expires) — there is no PIN recovery by
  design.
- Orders always go through a confirmation dialog; destructive actions (close
  position, cancel order, turn off lock, sign out) are confirmed too.
- **Confirm live orders** (optional, off by default; enable in Settings →
  Security): after the order confirmation dialog, live accounts ask for the app
  PIN or biometrics/device credential again before the order is sent. Demo
  accounts (cTrader demo environment) skip the extra step; MT5 accounts are
  treated as live. Turning app lock off also turns this off.
- Android manifest sets `allowBackup="false"` and `fullBackupContent="false"`
  so tokens are not copied by device backups.

## Project layout

```
lib/
  main.dart            bootstrap: restore session + security, run app
  app.dart             MaterialApp, AuthGate (splash/login/lock/pin-setup/home), deep links, lifecycle
  core/
    theme.dart         palette, gradients, text styles, ThemeData
    format.dart        price/volume/time formatting, account meta, initials
    api_client.dart    typed /api/mobile client + ApiException
  models/models.dart   Account, Position, PendingOrder, Candle, history, copy, auth, OrderDraft
  state/
    auth_controller.dart      session storage, Discord ticket exchange, base URL
    security_controller.dart  PIN hash, biometrics, lock/unlock
    chart_controller.dart     candles/quotes polling, draft seeding/drag clamping/TP rules
    app_controller.dart       accounts/positions/history/copy polling, trade/close/cancel
  chart/
    chart_geometry.dart  ChartViewport, ChartLayout, computeChartLayout
    chart_painter.dart   CandleChartPainter (candles, grid, zones, lines, badges, crosshair)
    candle_chart.dart    gestures: pan/zoom/crosshair/line drag/double-tap TP reset
  screens/
    login_screen.dart, lock_screen.dart, pin_setup.dart, home_shell.dart,
    chart_screen.dart, positions_screen.dart, history_screen.dart, copy_screen.dart,
    account_switcher.dart, settings_sheet.dart
  widgets/
    glass.dart           AmbientBackdrop, GlassCard, buttons, chips, banners
    feedback.dart        toast + confirm dialog
    order_confirmation.dart  PIN/biometric re-auth sheet for live orders
    order_ticket.dart    synced order ticket sheet
test/                    unit tests (format, models, chart controller, geometry, security)
```

## Polling cadence

| Data | Interval | Notes |
| --- | --- | --- |
| Quotes (bid/ask) | 2 s | paused when app backgrounded or lock screen shown |
| Candles | 3 s | current symbol + timeframe |
| Positions / pending | 3 s | current account |
| Accounts | 6 s | current selection kept, stale replies discarded |
| History | 5 s | only while History tab is visible |
| Copy status | 5 s | only while Copy tab is visible; unsaved edits preserved |
