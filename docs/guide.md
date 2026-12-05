# Guide

Detailed setup, configuration, and development notes for Dockyard.

> Status: the daemon is functional and tested; the Linux client is implemented.
> Packaging and OS keyring storage are the main open items.

## Client setup

Flutter is managed with [FVM](https://fvm.app/). Always use `fvm flutter`,
never bare `flutter`. The SDK is pinned to **3.50.1** in `app/.fvmrc`.

```bash
cd app
fvm flutter pub get
fvm flutter run -d linux
```

On first launch, open **Settings** in the left rail and enter the daemon URL
(for example `https://dockyard.example.com`, or `http://127.0.0.1:8080` for a
local daemon) and the admin token. Connection edits are saved automatically
after a short pause in typing, so the live WebSocket is not restarted for every
keystroke; **Test connection** verifies the current values. The session and
live WebSocket connection run in the background.

To monitor more than one daemon, press **+** just after the last session tab.
Leave the URL and token blank to create an empty session, then fill it in from
**Settings**. Every tab keeps its own metrics/container WebSocket alive, so
switching tabs does not reconnect or lose history. Container log streams pause
while a tab is hidden and resume when you return. `Ctrl+1`–`Ctrl+9` select the
first nine tabs, `Ctrl+0` selects the tenth, and `Ctrl+Tab` / `Ctrl+Shift+Tab`
cycle. Tabs that overflow scroll horizontally; use the scrollbar or the mouse
wheel over the tab strip.

Use **Containers → Logs** on any container, or open the **Logs** section and
pick a container there. Running containers stream new output; stopped
containers show a snapshot.

The Linux window opens maximized. Press `F11` to toggle fullscreen, or `Escape`
to leave it.

The admin token is stored in the desktop app's local preferences. Use a
dedicated strong token and keep the daemon on a trusted network or behind TLS.

## API

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/healthz` | Liveness probe (no auth) |
| `POST` | `/api/v1/auth/login` | Exchange admin token for a JWT |
| `GET` | `/api/v1/containers` | List containers |
| `POST` | `/api/v1/containers/{id}/start` | Start a container |
| `POST` | `/api/v1/containers/{id}/stop` | Stop a container |
| `POST` | `/api/v1/containers/{id}/restart` | Restart a container |
| `GET` | `/api/v1/containers/{id}/logs` | Tail or follow container output (NDJSON) |
| `GET` | `/api/v1/metrics` | Latest metric sample |
| `GET` | `/api/v1/metrics/history` | In-memory metric window |
| `GET` | `/api/v1/ws` | Live metrics + container updates |

Details: [../api/openapi.yaml](../api/openapi.yaml) and
[../api/websocket.md](../api/websocket.md).

### Example

```bash
curl http://127.0.0.1:8080/healthz

TOKEN=$(curl -s -X POST http://127.0.0.1:8080/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d "{\"token\":\"$DOCKYARD_ADMIN_TOKEN\"}" | jq -r .token)

curl -H "Authorization: Bearer $TOKEN" http://127.0.0.1:8080/api/v1/containers
```

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `DOCKYARD_ADMIN_TOKEN` | required | Login secret, at least 16 characters |
| `DOCKYARD_ADDR` | `127.0.0.1:8080` | Non-loopback listeners require TLS unless insecure binding is explicitly enabled |
| `DOCKYARD_TLS_CERT_FILE` / `DOCKYARD_TLS_KEY_FILE` | empty | TLS certificate and key; set both to enable HTTPS |
| `DOCKYARD_ALLOW_INSECURE_HTTP_BIND` | `false` | Explicit opt-in for non-loopback HTTP; only use behind a trusted, loopback-bound deployment |
| `DOCKYARD_DOCKER_HOST` | `DOCKER_HOST` or `unix:///var/run/docker.sock` | Unix socket or verified HTTPS Engine endpoint |
| `DOCKYARD_TOKEN_TTL` | `12h` | Session JWT lifetime |
| `DOCKYARD_METRICS_INTERVAL` | `2s` | Sampling/broadcast interval |
| `DOCKYARD_HISTORY_SIZE` | `150` | Samples kept in memory |
| `DOCKYARD_CONTAINER_POLL_INTERVAL` | `5s` | Container change detection |
| `DOCKYARD_STATS_INTERVAL` | `5s` | Container CPU/memory/network sampling |
| `DOCKYARD_PROC_PATH` | `/proc` | Host proc mount |
| `DOCKYARD_DISK_PATH` | `/` | Filesystem to report |
| `DOCKYARD_ALLOWED_ORIGINS` | empty | Browser origins for WebSocket |
| `DOCKYARD_SHUTDOWN_TIMEOUT` | `10s` | Graceful shutdown budget |

For remote access, keep the daemon on loopback behind a TLS-terminating reverse
proxy, or configure the daemon's TLS certificate and key. Do not expose
plaintext HTTP publicly.

## Development

```bash
make app-run        # fvm flutter run -d linux
make app-test       # fvm flutter test
make app-analyze    # fvm flutter analyze
make daemon-run     # go run ./cmd/dockyardd
make daemon-check   # gofmt, go vet, go test
```

Daemon tests use a fake HTTP server and a real Unix socket, so Docker is not
required:

```bash
cd daemon
go test -race ./...
```

## Roadmap

1. OS keyring storage for the admin token.
2. Generate the API client from `api/openapi.yaml`.
3. TLS reverse proxy in `deploy/compose.yaml`.
4. Linux packaging (Flatpak/AppImage), release automation, and license.
