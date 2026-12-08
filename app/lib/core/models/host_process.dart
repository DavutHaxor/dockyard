class HostProcess {
  const HostProcess({
    required this.pid,
    required this.user,
    required this.command,
    required this.runtimeSeconds,
    required this.cpuPercent,
    required this.memoryBytes,
    required this.memoryPercent,
  });

  final int pid;
  final String user;
  final String command;
  final double runtimeSeconds;
  final double cpuPercent;
  final int memoryBytes;
  final double memoryPercent;

  factory HostProcess.fromJson(Map<String, dynamic> json) => HostProcess(
    pid: (json['pid'] as num?)?.toInt() ?? 0,
    user: json['user'] as String? ?? '',
    command: json['command'] as String? ?? '',
    runtimeSeconds: (json['runtime_seconds'] as num?)?.toDouble() ?? 0,
    cpuPercent: (json['cpu_percent'] as num?)?.toDouble() ?? 0,
    memoryBytes: (json['memory_bytes'] as num?)?.toInt() ?? 0,
    memoryPercent: (json['memory_percent'] as num?)?.toDouble() ?? 0,
  );
}
