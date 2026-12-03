class ContainerStatsSample {
  const ContainerStatsSample({
    required this.timestamp,
    required this.cpuPercent,
    required this.networkRxBytesPerSecond,
    required this.networkTxBytesPerSecond,
  });

  final DateTime timestamp;
  final double cpuPercent;
  final double networkRxBytesPerSecond;
  final double networkTxBytesPerSecond;
}
