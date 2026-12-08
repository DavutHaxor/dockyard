import '../models/activity.dart';
import '../models/container.dart';
import '../models/container_stats.dart';
import '../models/container_stats_sample.dart';
import '../models/host_process.dart';
import '../models/metrics_sample.dart';
import 'live_controller.dart';
import 'live_state.dart';

class FakeLiveController extends LiveController {
  FakeLiveController(super.api, super.settings)
    : super(initialState: _initialState());

  static final _fixedNow = DateTime.utc(2025, 1, 1, 12);

  @override
  void start() {}

  @override
  Future<void> refresh() async {}

  @override
  void retry() {}

  @override
  Future<void> performAction(String id, ContainerAction action) async {
    final containers = [
      for (final container in state.containers)
        if (container.id == id) _applyAction(container, action) else container,
    ];
    final updated = containers.firstWhere((container) => container.id == id);
    final kind = switch (action) {
      ContainerAction.start => ActivityEventKind.containerStarted,
      ContainerAction.stop => ActivityEventKind.containerStopped,
      ContainerAction.restart => ActivityEventKind.containerStarted,
    };
    final event = ActivityEvent(
      id: 'fake:${state.events.length}',
      kind: kind,
      timestamp: _fixedNow,
      detail: updated.name,
    );
    state = state.copyWith(
      containers: containers,
      events: [event, ...state.events].take(100).toList(growable: false),
      lastUpdated: _fixedNow,
    );
  }

  static DockerContainer _applyAction(
    DockerContainer container,
    ContainerAction action,
  ) {
    final state = switch (action) {
      ContainerAction.start || ContainerAction.restart => 'running',
      ContainerAction.stop => 'exited',
    };
    return DockerContainer(
      id: container.id,
      name: container.name,
      image: container.image,
      state: state,
      status: state == 'running' ? 'Up a few seconds' : 'Exited (0)',
      created: container.created,
      ports: container.ports,
    );
  }

  static LiveState _initialState() {
    final history = List<MetricsSample>.generate(
      60,
      _makeSample,
      growable: false,
    );
    final containers = _makeContainers();
    final stats = <String, ContainerStats>{};
    final statsHistory = List<ContainerStatsSample>.generate(
      60,
      _makeContainerStatsSample,
      growable: false,
    );
    for (var index = 0; index < containers.length; index++) {
      final container = containers[index];
      if (!container.isRunning) continue;
      stats[container.id] = ContainerStats(
        containerId: container.id,
        timestamp: _fixedNow,
        cpuPercent: _containerCpu[index],
        memoryUsedBytes: _containerMemoryBytes[index],
        memoryLimitBytes: 4 * 1024 * 1024 * 1024,
        memoryPercent:
            _containerMemoryBytes[index] / (4 * 1024 * 1024 * 1024) * 100,
        networkRxBytesPerSecond: _containerRx[index],
        networkTxBytesPerSecond: _containerTx[index],
        pids: _containerPids[index],
      );
    }
    return LiveState(
      configured: true,
      status: LiveStatus.live,
      history: history,
      containers: containers,
      containerStats: stats,
      containerStatsHistory: statsHistory,
      processes: _makeProcesses(),
      events: [
        ActivityEvent(
          id: 'fake:event:1',
          kind: ActivityEventKind.containerStarted,
          timestamp: _fixedNow.subtract(const Duration(minutes: 8)),
          detail: 'dockyard-api',
        ),
        ActivityEvent(
          id: 'fake:event:2',
          kind: ActivityEventKind.containerStopped,
          timestamp: _fixedNow.subtract(const Duration(minutes: 23)),
          detail: 'redis-cache',
        ),
      ],
      alerts: [
        ThresholdAlert(
          id: 'fake:alert:1',
          timestamp: _fixedNow.subtract(const Duration(minutes: 3)),
          metric: 'memory',
          severity: AlertSeverity.warning,
          value: 78,
          threshold: 75,
        ),
      ],
      lastUpdated: _fixedNow,
    );
  }

  static List<DockerContainer> _makeContainers() {
    final now = _fixedNow.millisecondsSinceEpoch ~/ 1000;
    return [
      DockerContainer(
        id: 'fake-container-001',
        name: 'dockyard-api',
        image: 'ghcr.io/dockyard/api:latest',
        state: 'running',
        status: 'Up 2 hours',
        created: now - 7200,
        ports: const [
          ContainerPort(
            privatePort: 8080,
            publicPort: 8080,
            type: 'tcp',
            ip: '0.0.0.0',
          ),
        ],
      ),
      DockerContainer(
        id: 'fake-container-002',
        name: 'postgres-db',
        image: 'postgres:16',
        state: 'running',
        status: 'Up 5 hours (healthy)',
        created: now - 18000,
        ports: const [
          ContainerPort(
            privatePort: 5432,
            publicPort: 5432,
            type: 'tcp',
            ip: '127.0.0.1',
          ),
        ],
      ),
      DockerContainer(
        id: 'fake-container-003',
        name: 'redis-cache',
        image: 'redis:7-alpine',
        state: 'exited',
        status: 'Exited (0) 12 minutes ago',
        created: now - 86400,
        ports: const [],
      ),
      DockerContainer(
        id: 'fake-container-004',
        name: 'nginx-proxy',
        image: 'nginx:1.27',
        state: 'running',
        status: 'Up 1 day',
        created: now - 86400,
        ports: const [
          ContainerPort(
            privatePort: 80,
            publicPort: 80,
            type: 'tcp',
            ip: '0.0.0.0',
          ),
          ContainerPort(
            privatePort: 443,
            publicPort: 443,
            type: 'tcp',
            ip: '0.0.0.0',
          ),
        ],
      ),
      DockerContainer(
        id: 'fake-container-005',
        name: 'worker-queue',
        image: 'ghcr.io/dockyard/worker:latest',
        state: 'paused',
        status: 'Up 35 minutes (Paused)',
        created: now - 2100,
        ports: const [],
      ),
      DockerContainer(
        id: 'fake-container-006',
        name: 'prometheus',
        image: 'prom/prometheus:latest',
        state: 'running',
        status: 'Up 3 days',
        created: now - 259200,
        ports: const [
          ContainerPort(
            privatePort: 9090,
            publicPort: 9090,
            type: 'tcp',
            ip: '127.0.0.1',
          ),
        ],
      ),
    ];
  }

  static List<HostProcess> _makeProcesses() => const [
    HostProcess(
      pid: 812,
      user: 'dockyard',
      command: 'dockyardd --config /etc/dockyard/config.yaml',
      runtimeSeconds: 86400,
      cpuPercent: 26.4,
      memoryBytes: 734003200,
      memoryPercent: 2.14,
    ),
    HostProcess(
      pid: 1042,
      user: 'postgres',
      command: 'postgres: checkpointer',
      runtimeSeconds: 86320,
      cpuPercent: 9.8,
      memoryBytes: 536870912,
      memoryPercent: 1.56,
    ),
    HostProcess(
      pid: 1110,
      user: 'postgres',
      command: 'postgres: writer process',
      runtimeSeconds: 86275,
      cpuPercent: 7.2,
      memoryBytes: 402653184,
      memoryPercent: 1.17,
    ),
    HostProcess(
      pid: 1287,
      user: 'root',
      command: 'nginx: worker process',
      runtimeSeconds: 86000,
      cpuPercent: 4.6,
      memoryBytes: 201326592,
      memoryPercent: 0.59,
    ),
    HostProcess(
      pid: 1301,
      user: 'prometheus',
      command: 'prometheus --config.file=/etc/prometheus.yml',
      runtimeSeconds: 85420,
      cpuPercent: 3.5,
      memoryBytes: 1073741824,
      memoryPercent: 3.13,
    ),
    HostProcess(
      pid: 1420,
      user: 'root',
      command: 'containerd-shim-runc-v2',
      runtimeSeconds: 85010,
      cpuPercent: 2.1,
      memoryBytes: 125829120,
      memoryPercent: 0.37,
    ),
    HostProcess(
      pid: 1512,
      user: 'dockyard',
      command: 'node /app/worker.js',
      runtimeSeconds: 7200,
      cpuPercent: 1.8,
      memoryBytes: 385875968,
      memoryPercent: 1.13,
    ),
    HostProcess(
      pid: 1624,
      user: 'root',
      command: 'systemd-journald',
      runtimeSeconds: 86400,
      cpuPercent: 1.2,
      memoryBytes: 75497472,
      memoryPercent: 0.22,
    ),
    HostProcess(
      pid: 1722,
      user: 'root',
      command: 'coredns -conf /etc/coredns/Corefile',
      runtimeSeconds: 72000,
      cpuPercent: 0.9,
      memoryBytes: 94371840,
      memoryPercent: 0.28,
    ),
    HostProcess(
      pid: 1819,
      user: 'root',
      command: 'python3 /opt/backup/worker.py',
      runtimeSeconds: 42000,
      cpuPercent: 0.5,
      memoryBytes: 268435456,
      memoryPercent: 0.78,
    ),
    HostProcess(
      pid: 1950,
      user: 'root',
      command: 'sshd: /usr/sbin/sshd -D',
      runtimeSeconds: 86200,
      cpuPercent: 0.3,
      memoryBytes: 50331648,
      memoryPercent: 0.15,
    ),
    HostProcess(
      pid: 2014,
      user: 'root',
      command: 'dockerd --host=fd://',
      runtimeSeconds: 86400,
      cpuPercent: 0.2,
      memoryBytes: 318767104,
      memoryPercent: 0.93,
    ),
    HostProcess(
      pid: 2177,
      user: 'root',
      command: 'fluent-bit --config=/fluent-bit.conf',
      runtimeSeconds: 64800,
      cpuPercent: 0.1,
      memoryBytes: 83886080,
      memoryPercent: 0.24,
    ),
    HostProcess(
      pid: 2234,
      user: 'root',
      command: 'bash -c sleep infinity',
      runtimeSeconds: 1800,
      cpuPercent: 0,
      memoryBytes: 16777216,
      memoryPercent: 0.05,
    ),
    HostProcess(
      pid: 2412,
      user: 'redis',
      command: 'redis-server *:6379',
      runtimeSeconds: 84000,
      cpuPercent: 0,
      memoryBytes: 142606336,
      memoryPercent: 0.42,
    ),
    HostProcess(
      pid: 2531,
      user: 'postgres',
      command: 'postgres: autovacuum launcher',
      runtimeSeconds: 86200,
      cpuPercent: 0,
      memoryBytes: 58720256,
      memoryPercent: 0.17,
    ),
    HostProcess(
      pid: 2711,
      user: 'root',
      command: 'nginx: master process nginx',
      runtimeSeconds: 86000,
      cpuPercent: 0,
      memoryBytes: 50331648,
      memoryPercent: 0.15,
    ),
    HostProcess(
      pid: 2840,
      user: 'dockyard',
      command: 'node /app/scheduler.js',
      runtimeSeconds: 3600,
      cpuPercent: 0,
      memoryBytes: 176160768,
      memoryPercent: 0.51,
    ),
    HostProcess(
      pid: 2921,
      user: 'root',
      command: 'systemd --system',
      runtimeSeconds: 86400,
      cpuPercent: 0,
      memoryBytes: 62914560,
      memoryPercent: 0.18,
    ),
  ];

  static MetricsSample _makeSample(int index) {
    final timestamp = _fixedNow.subtract(Duration(seconds: (59 - index) * 5));
    final cpuPercent = _hostCpu[index % _hostCpu.length];
    final memoryPercent = _hostMemoryPercent[index % _hostMemoryPercent.length];
    const memoryTotal = 32 * 1024 * 1024 * 1024;
    final memoryUsed = (memoryTotal * memoryPercent / 100).round();
    const diskTotal = 1024 * 1024 * 1024 * 1024;
    return MetricsSample(
      timestamp: timestamp,
      cpuPercent: cpuPercent,
      cpuCount: 12,
      load1: _load1[index % _load1.length],
      load5: _load5[index % _load5.length],
      load15: _load15[index % _load15.length],
      uptimeSeconds: 14 * 24 * 60 * 60,
      memory: MemoryUsage(
        totalBytes: memoryTotal,
        usedBytes: memoryUsed,
        availableBytes: memoryTotal - memoryUsed,
        percent: memoryPercent,
      ),
      disk: DiskUsage(
        path: '/',
        totalBytes: diskTotal,
        usedBytes: 665719930839,
        freeBytes: 433739814937,
        percent: 62.0,
      ),
    );
  }
}

const _hostCpu = [24.0, 31.0, 29.0, 44.0, 37.0, 52.0, 48.0, 34.0, 41.0, 27.0];
const _hostMemoryPercent = [67.0, 68.0, 67.5, 69.0, 70.0, 68.5, 71.0, 69.5];
const _load1 = [1.2, 1.8, 2.1, 1.6, 2.8, 3.1, 2.4, 1.9];
const _load5 = [1.0, 1.1, 1.3, 1.4, 1.6, 1.7, 1.8, 1.8];
const _load15 = [0.8, 0.9, 0.9, 1.0, 1.1, 1.2, 1.2, 1.3];
const List<double> _containerCpu = [23.6, 8.2, 0, 1.4, 0, 6.8];
const _containerMemoryBytes = [
  640 * 1024 * 1024,
  390 * 1024 * 1024,
  0,
  72 * 1024 * 1024,
  0,
  1200 * 1024 * 1024,
];
const List<double> _containerRx = [172000.0, 84000.0, 0, 26000.0, 0, 63000.0];
const List<double> _containerTx = [98000.0, 32000.0, 0, 15000.0, 0, 42000.0];
const _containerPids = [22, 14, 0, 8, 0, 19];
const _containerCpuTrend = [16.0, 20.0, 18.0, 23.0, 21.0, 24.0, 23.6, 23.6];
const _containerRxTrend = [120000.0, 150000.0, 135000.0, 164000.0];
const _containerTxTrend = [70000.0, 78000.0, 86000.0, 98000.0];

ContainerStatsSample _makeContainerStatsSample(int index) {
  final timestamp = DateTime.utc(
    2025,
    1,
    1,
    12,
  ).subtract(Duration(seconds: (59 - index) * 5));
  return ContainerStatsSample(
    timestamp: timestamp,
    cpuPercent: _containerCpuTrend[index % _containerCpuTrend.length],
    networkRxBytesPerSecond:
        _containerRxTrend[index % _containerRxTrend.length],
    networkTxBytesPerSecond:
        _containerTxTrend[index % _containerTxTrend.length],
  );
}
