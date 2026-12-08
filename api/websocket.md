# WebSocket protocol

Connect to `GET /api/v1/ws` and authenticate using one of these methods:

- Desktop clients send `Authorization: Bearer <session-jwt>` during the
  upgrade.
- Browser clients first request `POST /api/v1/auth/ws-ticket` with the JWT in
  the Authorization header, then connect with the returned `?ticket=...`.
  Tickets expire after 30 seconds, are bound to the request's `Origin`, and
  can be used once. Never put a session JWT in the WebSocket URL.

The connection is server-to-client only. Messages sent by the client are
ignored; commands stay on REST so they are easy to retry and reason about.

## Envelope

Every text frame is a JSON object:

```json
{ "type": "metrics", "data": { } }
```

`type` is one of `snapshot`, `metrics`, `containers`, `container_stats`,
`processes`, or `container_event`.

## Events

### `snapshot`

Sent immediately after the connection opens. It replaces client state, so a
reconnect does not need a separate history fetch.

```json
{
  "type": "snapshot",
  "data": {
    "metrics": {
      "timestamp": "2026-10-25T12:00:00Z",
      "cpu_percent": 12.4,
      "cpu_count": 8,
      "load_1": 0.42,
      "load_5": 0.38,
      "load_15": 0.31,
      "uptime_seconds": 86400,
      "memory": {
        "total_bytes": 17179869184,
        "used_bytes": 6871947673,
        "available_bytes": 10307921511,
        "percent": 40
      },
      "disk": {
        "path": "/",
        "total_bytes": 511101108224,
        "used_bytes": 204440443289,
        "free_bytes": 306660664935,
        "percent": 40
      }
    },
    "history": [],
    "containers": [],
    "container_stats": [],
    "processes": []
  }
}
```

`metrics` is `null` until the first sample is collected. `history` is the
in-memory window, oldest first (at most `DOCKYARD_HISTORY_SIZE` samples).
`containers` is the same shape as `GET /api/v1/containers`; it is empty if the
Docker Engine is unreachable. `container_stats` is the latest resource sample
per running container, the same shape as `GET /api/v1/containers/stats`.

### `metrics`

Sent every `DOCKYARD_METRICS_INTERVAL` (default 2s). `data` is one
`MetricsSample` object, exactly as returned by `GET /api/v1/metrics`.

### `containers`

Sent when the container list differs from the previous poll (default every 5s).
`data` is an array of container objects, the same shape as the `containers`
field above. Actions such as start/stop eventually show up here when the
watcher observes the new state.

### `container_stats`

Sent every `DOCKYARD_STATS_INTERVAL` (default 5s) for running containers.
`data` is an array of `ContainerStats` objects, the same shape as
`GET /api/v1/containers/stats`. Stats are keyed by the full container ID; the
client should replace its previous map rather than append.

### `container_event`

Sent when Docker reports a container `start`, `stop`, or `die` event.

```json
{
  "type": "container_event",
  "data": {
    "timestamp": "2026-12-03T12:00:00Z",
    "action": "start",
    "container_id": "abc123",
    "container_name": "web"
  }
}
```

Events are streamed live and are not replayed after reconnecting.

### `processes`

Sent every `DOCKYARD_METRICS_INTERVAL` (default 2s). `data` is an array of
process records, the same shape as the `processes` field from
`GET /api/v1/processes`. The list replaces the previous snapshot. CPU is
calculated from consecutive samples; each process starts at 0% until a second
sample is available. The snapshot's `processes` array is empty until the first
successful scan.

## Client behavior

- Treat `snapshot` as authoritative and replace local state.
- Keep at most the `history` window from the snapshot; append subsequent
  `metrics` events.
- Replace the container stats map on each `container_stats` event; entries for
  stopped or removed containers are dropped by the daemon.
- Reconnect with exponential backoff. A new connection always begins with a
  fresh snapshot, so no events need to be replayed.
- Slow clients may miss events: the hub drops them rather than blocking the
  server. The next sample is at most one interval away.
