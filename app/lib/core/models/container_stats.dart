class ContainerStats {
  const ContainerStats({
    required this.containerId,
    required this.timestamp,
    required this.cpuPercent,
    required this.memoryUsedBytes,
    required this.memoryLimitBytes,
    required this.memoryPercent,
    required this.networkRxBytesPerSecond,
    required this.networkTxBytesPerSecond,
    required this.pids,
  });

  final String containerId;
  final DateTime timestamp;
  final double cpuPercent;
  final int memoryUsedBytes;
  final int memoryLimitBytes;
  final double memoryPercent;
  final double networkRxBytesPerSecond;
  final double networkTxBytesPerSecond;
  final int pids;

  factory ContainerStats.fromJson(Map<String, dynamic> json) => ContainerStats(
    containerId: json['container_id'] as String? ?? '',
    timestamp:
        DateTime.tryParse(json['timestamp'] as String? ?? '') ??
        DateTime.now().toUtc(),
    cpuPercent: (json['cpu_percent'] as num?)?.toDouble() ?? 0,
    memoryUsedBytes: (json['memory_used_bytes'] as num?)?.toInt() ?? 0,
    memoryLimitBytes: (json['memory_limit_bytes'] as num?)?.toInt() ?? 0,
    memoryPercent: (json['memory_percent'] as num?)?.toDouble() ?? 0,
    networkRxBytesPerSecond:
        (json['network_rx_bytes_per_second'] as num?)?.toDouble() ?? 0,
    networkTxBytesPerSecond:
        (json['network_tx_bytes_per_second'] as num?)?.toDouble() ?? 0,
    pids: (json['pids'] as num?)?.toInt() ?? 0,
  );
}
