enum ActivityEventKind {
  containerStarted,
  containerStopped,
  containerDied,
  daemonDisconnected,
  thresholdWarning,
  thresholdCritical,
}

class ActivityEvent {
  const ActivityEvent({
    required this.id,
    required this.kind,
    required this.timestamp,
    required this.detail,
  });

  final String id;
  final ActivityEventKind kind;
  final DateTime timestamp;
  final String detail;

  static ActivityEvent? fromContainerJson(Map<String, dynamic> json) {
    final action = json['action'];
    final kind = switch (action) {
      'start' => ActivityEventKind.containerStarted,
      'stop' => ActivityEventKind.containerStopped,
      'die' => ActivityEventKind.containerDied,
      _ => null,
    };
    if (kind == null) return null;

    final timestamp = DateTime.tryParse(json['timestamp'] as String? ?? '');
    if (timestamp == null) return null;
    final containerId = json['container_id'] as String? ?? '';
    final name = (json['container_name'] as String? ?? '').trim();
    final detail = name.isNotEmpty ? name : containerId;
    return ActivityEvent(
      id: '${timestamp.microsecondsSinceEpoch}:$action:$containerId',
      kind: kind,
      timestamp: timestamp,
      detail: detail.isEmpty ? 'Unknown container' : detail,
    );
  }
}

enum AlertSeverity { warning, critical }

class ThresholdAlert {
  const ThresholdAlert({
    required this.id,
    required this.timestamp,
    required this.metric,
    required this.severity,
    required this.value,
    required this.threshold,
  });

  final String id;
  final DateTime timestamp;
  final String metric;
  final AlertSeverity severity;
  final double value;
  final double threshold;
}
