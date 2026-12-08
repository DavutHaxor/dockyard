# Dockyard client

Flutter desktop client for the Dockyard daemon. Linux is the first target; web
and mobile can be added later with
`fvm flutter create --platforms=web,android,ios,macos,windows .`.

The UI uses Material 3, browser-style session tabs across the top, and a
permanent left navigation rail with seven sections: **Overview**, **Containers**,
**Logs**, **Metrics**, **Events**, **Alerts**, and **Settings**. Each tab is an independent daemon
connection with its own server URL, token, JWT, WebSocket, section state, and
logs, so several hosts can stay connected at once. There is no login screen: the
server URL and admin token live in Settings, and the client signs in in the
background, retries expired sessions once, and reconnects the WebSocket with
exponential backoff.

## Running

Flutter is pinned to **3.50.1** with FVM (`app/.fvmrc`). Always prefix Flutter
commands with `fvm`:

```bash
fvm flutter pub get
fvm flutter run -d linux
```

If FVM has not installed the pinned SDK on this machine yet:

```bash
fvm install
```

On first launch, open **Settings**, enter the daemon URL and admin token, then
save. The Overview page links to Settings until a token is configured. To monitor
another daemon, use the **+** button after the last session tab.

The Linux window starts maximized. Press `F11` to toggle fullscreen, or
`Escape` to leave it.

### Debug options

Pass `--debug=<option>` arguments to `main` (separate multiple options with
commas):

- `fake_api` — uses fixed local metrics, containers, logs, and processes.
- `quit_after_load` — exits after the first frame is rendered. Useful for
  verifying that startup and the initial UI complete without errors.

Example: `--debug=fake_api,quit_after_load`.

## What the app does

- **Sessions**: each top tab owns its own daemon connection. Tabs show a live
  status dot, can be closed with the tab button or a middle click, and scroll
  horizontally with a scrollbar once they overflow. `Ctrl+1`–`Ctrl+9` select the
  first nine tabs, `Ctrl+0` selects the tenth, and `Ctrl+Tab` /
  `Ctrl+Shift+Tab` cycle forward and backward. Submitting the add dialog with
  the URL and token blank creates an empty session you can configure later.
  Metric and container sockets stay connected for every tab; log streams only
  run for the visible tab.
- **Overview**: metric tiles with sparklines, host details, and a container
  preview. It shows a setup prompt when no token is configured.
- **Containers**: search and filter the daemon's container list; start, stop,
  and restart containers with inline progress and error feedback.
- **Logs**: pick a container, read recent stdout/stderr, and follow live output
  for running containers. The terminal-style viewer auto-scrolls and can be
  cleared, reloaded, or exported as a text/JSON file (or copied to the
  clipboard).
- **Metrics**: 60+ sample CPU, memory, and disk trend charts plus system details
  such as load average, uptime, and filesystem usage. Hover a trend graph to
  inspect a sample's timestamp and value.
- **Events**: last 500 events in the session's in-memory timeline, including
  container starts, stops, exits, daemon disconnects, and threshold crossings.
- **Alerts**: currently stopped containers plus threshold-crossing history,
  retained until dismissed.
- **Settings**: server URL and admin token form with validation that saves
  automatically after a short pause in typing, a live connection status card,
  test-connection action, token clearing, and an appearance section with
  full-width app/accent color boxes, black, and per-row intensity sliders
  applied app-wide.
- Data arrives over `GET /api/v1/ws`; REST is used for snapshots, container
  actions, and log streams.

The admin token is stored in the local settings file
(`~/.config/dockyard/settings.json`, or `$XDG_CONFIG_HOME/dockyard/settings.json`
when set) and hidden in the form by default. The show/hide toggles for the
server URL and admin token are remembered in the `visibility` section. Moving
the token to the OS keyring is tracked as a follow-up; use a dedicated strong
token and a trusted network or TLS reverse proxy.

The file is pretty-printed JSON with named sections, so it can be inspected or
edited by hand:

```json
{
  "version": 1,
  "activeSession": "default",
  "sessions": [
    {
      "id": "default",
      "name": "Home lab",
      "server_url": "https://dockyard.example.com",
      "admin_token": "…",
      "warning_threshold": 75.0,
      "critical_threshold": 90.0,
      "show_server_url": false
    }
  ],
  "theme": {
    "background": "blue",
    "accent": "amber",
    "backgroundIntensity": 0.05,
    "accentIntensity": 1.0
  },
  "visibility": {
    "serverUrl": true,
    "adminToken": false
  }
}
```

## Structure

```
lib/
├── main.dart                    entry point; loads the settings file
├── app.dart                     MaterialApp, Material 3 themes, shell
├── api/generated/               reserved for generated API models
├── core/
│   ├── config/                  session model, settings, validation, persistence
│   ├── models/                  container and metric DTOs
│   ├── network/                 REST client, session exchange, WS URI
│   ├── state/                   live WebSocket state, navigation providers
│   ├── theme/                   appearance settings and generated Material 3 themes
│   └── utils/                   byte/percent/time formatters
├── features/
│   ├── shell/presentation/      session tabs, left NavigationRail, page host
│   ├── overview/presentation/   dashboard and setup prompt
│   ├── containers/presentation/ list, search, filters, actions
│   ├── logs/presentation/       container selector and live log terminal
│   ├── metrics/presentation/    trend charts and system details
├── events/presentation/     container, daemon, and threshold event history
├── alerts/presentation/     dismissible threshold alert history
│   └── settings/presentation/   connection form and live status
└── shared/widgets/              reusable presentation widgets
```

State management is Riverpod 2 (`flutter_riverpod`). `SessionController` owns the
tab list and persists it to `$XDG_CONFIG_HOME/dockyard/settings.json` (default
`~/.config/dockyard/settings.json`), migrating the old single-server keys into
the first session. The API client, live WebSocket controller, section
selection, and log selection/stream are all provider families keyed by session
ID, so every tab keeps its own connection and state. Hand-written models mirror
`../api/openapi.yaml`.

## Checks

```bash
fvm flutter analyze
fvm flutter test
fvm flutter build linux --release
```
