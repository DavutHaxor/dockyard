import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/container_log_line.dart';

/// File formats offered when exporting a container's log buffer.
enum LogExportFormat {
  text('log'),
  json('json');

  const LogExportFormat(this.extension);

  final String extension;
}

/// Formats and saves the log lines currently held by the Logs tab.
abstract final class LogExporter {
  static String encode(
    List<ContainerLogLine> lines,
    LogExportFormat format, {
    required String containerName,
    DateTime? exportedAt,
    bool includeHeader = true,
  }) {
    final timestamp = (exportedAt ?? DateTime.now()).toUtc();
    return switch (format) {
      LogExportFormat.text => _encodeText(
        lines,
        containerName: containerName,
        exportedAt: timestamp,
        includeHeader: includeHeader,
      ),
      LogExportFormat.json => _encodeJson(
        lines,
        containerName: containerName,
        exportedAt: timestamp,
      ),
    };
  }

  /// Writes [content] to a new file in the user's Downloads directory.
  ///
  /// A timestamp in the file name keeps repeated exports from overwriting each
  /// other; if a file with the same name already exists, a counter is appended.
  /// Pass [directory] to override the destination, as tests do.
  static Future<File> save({
    required String content,
    required String containerName,
    required LogExportFormat format,
    DateTime? exportedAt,
    Directory? directory,
  }) async {
    final target = directory ?? await _exportDirectory();
    await target.create(recursive: true);

    final file = await _uniqueFile(
      target,
      fileName(
        containerName: containerName,
        format: format,
        exportedAt: exportedAt,
      ),
    );
    await file.writeAsString(content, flush: true);
    return file;
  }

  static String fileName({
    required String containerName,
    required LogExportFormat format,
    DateTime? exportedAt,
  }) {
    final timestamp = exportedAt ?? DateTime.now();
    final stamp =
        '${timestamp.year.toString().padLeft(4, '0')}'
        '${_two(timestamp.month)}${_two(timestamp.day)}'
        '-${_two(timestamp.hour)}${_two(timestamp.minute)}'
        '${_two(timestamp.second)}';
    return 'dockyard-${_slug(containerName)}-$stamp.${format.extension}';
  }

  static String _encodeText(
    List<ContainerLogLine> lines, {
    required String containerName,
    required DateTime exportedAt,
    required bool includeHeader,
  }) {
    final buffer = StringBuffer();
    if (includeHeader) {
      buffer
        ..writeln('# Dockyard container logs')
        ..writeln('# Container: $containerName')
        ..writeln('# Exported: ${exportedAt.toIso8601String()}')
        ..writeln('# Lines: ${lines.length}')
        ..writeln();
    }

    for (final line in lines) {
      final timestamp = line.timestamp;
      if (timestamp != null && timestamp.isNotEmpty) {
        buffer.write('$timestamp ');
      }
      buffer
        ..write('[${line.stream}] ')
        ..writeln(line.message);
    }
    return buffer.toString();
  }

  static String _encodeJson(
    List<ContainerLogLine> lines, {
    required String containerName,
    required DateTime exportedAt,
  }) {
    final payload = {
      'container': containerName,
      'exported_at': exportedAt.toIso8601String(),
      'line_count': lines.length,
      'lines': [
        for (final line in lines)
          {
            'timestamp': line.timestamp,
            'stream': line.stream,
            'message': line.message,
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static Future<Directory> _exportDirectory() async {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) return downloads;
    } catch (_) {
      // Fall through to a manually resolved Downloads folder.
    }

    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      return Directory('$home/Downloads');
    }

    return getApplicationSupportDirectory();
  }

  static Future<File> _uniqueFile(Directory directory, String name) async {
    final dot = name.lastIndexOf('.');
    final base = dot <= 0 ? name : name.substring(0, dot);
    final extension = dot <= 0 ? '' : name.substring(dot);

    var candidate = File('${directory.path}/$name');
    var suffix = 2;
    while (await candidate.exists()) {
      candidate = File('${directory.path}/$base-$suffix$extension');
      suffix++;
    }
    return candidate;
  }

  static String _slug(String value) {
    final slug = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return slug.isEmpty ? 'container' : slug;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
