/// One decoded line from a container's stdout or stderr stream.
class ContainerLogLine {
  const ContainerLogLine({
    required this.stream,
    required this.message,
    this.timestamp,
  });

  final String stream;
  final String message;
  final String? timestamp;

  factory ContainerLogLine.fromJson(Map<String, dynamic> json) {
    final rawTimestamp = json['timestamp'] as String?;
    return ContainerLogLine(
      stream: json['stream'] as String? ?? 'stdout',
      message: json['message'] as String? ?? '',
      timestamp: rawTimestamp == null || rawTimestamp.isEmpty
          ? null
          : rawTimestamp,
    );
  }

  bool get isStderr => stream == 'stderr';

  DateTime? get time =>
      timestamp == null ? null : DateTime.tryParse(timestamp!);
}
