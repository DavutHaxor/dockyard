import 'package:dockyard/core/utils/host_health.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('assessHostHealth', () {
    test('is healthy when resources are low and all containers run', () {
      final health = assessHostHealth(
        cpuPercent: 20,
        memoryPercent: 40,
        diskPercent: 60,
        stoppedContainers: 0,
      );

      expect(health.level, HostHealth.healthy);
      expect(health.isHealthy, isTrue);
      expect(health.reasons, isEmpty);
    });

    test('warns when a resource crosses the warning threshold', () {
      final health = assessHostHealth(
        cpuPercent: 80,
        memoryPercent: 40,
        diskPercent: 60,
        stoppedContainers: 0,
      );

      expect(health.level, HostHealth.warning);
      expect(health.reasons, ['CPU at 80%']);
    });

    test('is critical when a resource crosses the critical threshold', () {
      final health = assessHostHealth(
        cpuPercent: 20,
        memoryPercent: 40,
        diskPercent: 95,
        stoppedContainers: 0,
      );

      expect(health.level, HostHealth.critical);
      expect(health.reasons, ['Disk at 95%']);
    });

    test('critical wins over warnings and stopped containers', () {
      final health = assessHostHealth(
        cpuPercent: 80,
        memoryPercent: 95,
        diskPercent: 20,
        stoppedContainers: 2,
      );

      expect(health.level, HostHealth.critical);
      expect(health.reasons, [
        'Memory at 95%',
        'CPU at 80%',
        '2 containers stopped',
      ]);
    });

    test('stopped containers alone trigger a warning', () {
      final health = assessHostHealth(
        cpuPercent: 10,
        memoryPercent: 20,
        diskPercent: 30,
        stoppedContainers: 1,
      );

      expect(health.level, HostHealth.warning);
      expect(health.reasons, ['1 container stopped']);
    });

    test('ignores non-finite metric values', () {
      final health = assessHostHealth(
        cpuPercent: double.nan,
        memoryPercent: double.infinity,
        diskPercent: 10,
        stoppedContainers: 0,
      );

      expect(health.level, HostHealth.healthy);
      expect(health.reasons, isEmpty);
    });

    test('uses custom warning and critical thresholds', () {
      final health = assessHostHealth(
        cpuPercent: 60,
        memoryPercent: 55,
        diskPercent: 85,
        stoppedContainers: 0,
        warningThreshold: 50,
        criticalThreshold: 80,
      );

      expect(health.level, HostHealth.critical);
      expect(health.reasons, ['Disk at 85%', 'CPU at 60%', 'Memory at 55%']);
    });
  });
}
