import 'package:dockyard/core/models/container.dart';
import 'package:dockyard/core/models/container_log_line.dart';
import 'package:dockyard/core/models/container_stats.dart';
import 'package:dockyard/core/models/host_process.dart';
import 'package:dockyard/core/models/metrics_sample.dart';
import 'package:dockyard/core/state/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DockerContainer', () {
    test('parses the daemon payload', () {
      final container = DockerContainer.fromJson({
        'id': 'abc123',
        'name': 'traefik',
        'image': 'traefik:v3',
        'state': 'running',
        'status': 'Up 2 hours',
        'created': 1710000000,
        'ports': [
          {
            'private_port': 80,
            'public_port': 8080,
            'type': 'tcp',
            'ip': '0.0.0.0',
          },
          {'private_port': 443, 'type': 'tcp'},
        ],
      });

      expect(container.name, 'traefik');
      expect(container.isRunning, isTrue);
      expect(container.canStart, isFalse);
      expect(container.portLabels, ['8080 → 80/tcp', '443/tcp']);
    });

    test('treats missing values defensively', () {
      final container = DockerContainer.fromJson(const {});
      expect(container.name, 'unknown');
      expect(container.state, 'unknown');
      expect(container.ports, isEmpty);
      expect(container.isStopped, isTrue);
    });

    test('matches published and private ports for search', () {
      final container = DockerContainer.fromJson({
        'ports': [
          {'private_port': 80, 'public_port': 8080, 'type': 'tcp'},
          {'private_port': 443, 'type': 'tcp'},
        ],
      });

      expect(container.matchesPort('8080'), isTrue);
      expect(container.matchesPort('80'), isTrue);
      expect(container.matchesPort('443'), isTrue);
      expect(container.matchesPort('tcp'), isTrue);
      expect(container.matchesPort('9999'), isFalse);
      expect(container.matchesPort('  '), isFalse);
    });

    test('exposes labels for container actions', () {
      expect(ContainerAction.start.label, 'Start');
      expect(ContainerAction.stop.wireName, 'stop');
      expect(ContainerAction.restart.label, 'Restart');
    });
  });

  group('ContainerLogLine', () {
    test('parses timestamped stderr lines', () {
      final line = ContainerLogLine.fromJson({
        'stream': 'stderr',
        'timestamp': '2026-10-31T12:00:00.123Z',
        'message': 'boom',
      });

      expect(line.isStderr, isTrue);
      expect(line.message, 'boom');
      expect(line.time, DateTime.utc(2026, 10, 31, 12, 0, 0, 123));
    });

    test('treats empty timestamps as absent', () {
      final line = ContainerLogLine.fromJson({
        'stream': 'stdout',
        'timestamp': '',
        'message': 'hello',
      });

      expect(line.timestamp, isNull);
      expect(line.time, isNull);
      expect(line.isStderr, isFalse);
    });
  });

  group('ContainerStats', () {
    test('parses resource samples', () {
      final stats = ContainerStats.fromJson({
        'container_id': 'abc123',
        'timestamp': '2026-12-01T12:00:00Z',
        'cpu_percent': 12.5,
        'memory_used_bytes': 104857600,
        'memory_limit_bytes': 1073741824,
        'memory_percent': 9.77,
        'network_rx_bytes_per_second': 2048.5,
        'network_tx_bytes_per_second': 1024,
        'pids': 7,
      });

      expect(stats.containerId, 'abc123');
      expect(stats.timestamp, DateTime.utc(2026, 12, 1, 12));
      expect(stats.cpuPercent, 12.5);
      expect(stats.memoryUsedBytes, 104857600);
      expect(stats.memoryLimitBytes, 1073741824);
      expect(stats.memoryPercent, 9.77);
      expect(stats.networkRxBytesPerSecond, 2048.5);
      expect(stats.networkTxBytesPerSecond, 1024);
      expect(stats.pids, 7);
    });

    test('treats missing values defensively', () {
      final stats = ContainerStats.fromJson(const {});

      expect(stats.containerId, isEmpty);
      expect(stats.cpuPercent, 0);
      expect(stats.memoryUsedBytes, 0);
      expect(stats.memoryLimitBytes, 0);
      expect(stats.memoryPercent, 0);
      expect(stats.networkRxBytesPerSecond, 0);
      expect(stats.networkTxBytesPerSecond, 0);
      expect(stats.pids, 0);
    });
  });

  group('HostProcess', () {
    test('parses process resource details', () {
      final process = HostProcess.fromJson({
        'pid': 42,
        'user': 'dockyard',
        'command': '/usr/bin/worker --serve',
        'runtime_seconds': 123.5,
        'cpu_percent': 17.25,
        'memory_bytes': 1048576,
        'memory_percent': 0.1,
      });

      expect(process.pid, 42);
      expect(process.user, 'dockyard');
      expect(process.command, '/usr/bin/worker --serve');
      expect(process.runtimeSeconds, 123.5);
      expect(process.cpuPercent, 17.25);
      expect(process.memoryBytes, 1048576);
      expect(process.memoryPercent, 0.1);
    });

    test('defaults missing fields defensively', () {
      final process = HostProcess.fromJson(const {});

      expect(process.pid, 0);
      expect(process.user, isEmpty);
      expect(process.command, isEmpty);
      expect(process.runtimeSeconds, 0);
      expect(process.cpuPercent, 0);
      expect(process.memoryBytes, 0);
      expect(process.memoryPercent, 0);
    });
  });

  group('MetricsSample', () {
    test('parses nested memory and disk data', () {
      final sample = MetricsSample.fromJson({
        'timestamp': '2026-10-25T12:00:00Z',
        'cpu_percent': 12.5,
        'cpu_count': 8,
        'load_1': 0.4,
        'load_5': 0.3,
        'load_15': 0.2,
        'uptime_seconds': 86400,
        'memory': {
          'total_bytes': 1024,
          'used_bytes': 512,
          'available_bytes': 512,
          'percent': 50,
        },
        'disk': {
          'path': '/',
          'total_bytes': 2048,
          'used_bytes': 1024,
          'free_bytes': 1024,
          'percent': 50,
        },
      });

      expect(sample.cpuPercent, 12.5);
      expect(sample.cpuCount, 8);
      expect(sample.memory.totalBytes, 1024);
      expect(sample.disk.path, '/');
      expect(sample.timestamp, DateTime.utc(2026, 10, 25, 12));
    });
  });

  group('LiveState', () {
    test('derives histories and running counts', () {
      final running = DockerContainer.fromJson({
        'id': 'a',
        'name': 'a',
        'state': 'running',
      });
      final stopped = DockerContainer.fromJson({
        'id': 'b',
        'name': 'b',
        'state': 'exited',
      });
      final sample = MetricsSample.fromJson({
        'timestamp': '2026-10-25T12:00:00Z',
        'cpu_percent': 25,
        'memory': {'percent': 40},
        'disk': {'percent': 60},
      });

      final stats = ContainerStats.fromJson({
        'container_id': 'a',
        'cpu_percent': 25,
      });
      final state = LiveState(
        configured: true,
        status: LiveStatus.live,
        history: [sample],
        containers: [running, stopped],
        containerStats: {'a': stats},
      );

      expect(state.latest, sample);
      expect(state.cpuHistory, [25]);
      expect(state.memoryHistory, [40]);
      expect(state.diskHistory, [60]);
      expect(state.runningContainers, 1);
      expect(state.statsFor('a'), stats);
      expect(state.statsFor('b'), isNull);
    });

    test('clearMessage removes a previous error', () {
      const state = LiveState(
        configured: true,
        status: LiveStatus.error,
        message: 'offline',
      );

      final recovered = state.copyWith(
        status: LiveStatus.live,
        clearMessage: true,
      );
      expect(recovered.message, isNull);
      expect(recovered.status, LiveStatus.live);
    });
  });
}
