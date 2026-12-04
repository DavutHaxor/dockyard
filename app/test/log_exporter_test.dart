import 'dart:convert';
import 'dart:io';

import 'package:dockyard/core/models/container_log_line.dart';
import 'package:dockyard/core/utils/log_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const lines = [
    ContainerLogLine(
      stream: 'stdout',
      timestamp: '2026-12-04T10:00:00.000Z',
      message: 'server started',
    ),
    ContainerLogLine(stream: 'stderr', message: 'connection refused'),
  ];

  group('LogExporter text', () {
    test('writes a header, timestamps, streams, and messages', () {
      final encoded = LogExporter.encode(
        lines,
        LogExportFormat.text,
        containerName: 'web',
        exportedAt: DateTime.utc(2026, 12, 4, 10, 0, 5),
      );

      expect(encoded, contains('# Dockyard container logs'));
      expect(encoded, contains('# Container: web'));
      expect(encoded, contains('# Exported: 2026-12-04T10:00:05.000Z'));
      expect(encoded, contains('# Lines: 2'));
      expect(
        encoded,
        contains('2026-12-04T10:00:00.000Z [stdout] server started'),
      );
      expect(encoded, contains('[stderr] connection refused'));
    });

    test('can omit the header for clipboard copies', () {
      final encoded = LogExporter.encode(
        lines,
        LogExportFormat.text,
        containerName: 'web',
        includeHeader: false,
      );

      expect(encoded, isNot(contains('# Dockyard container logs')));
      expect(encoded, contains('[stdout] server started'));
    });
  });

  test('LogExporter JSON keeps the structured fields', () {
    final decoded = jsonDecode(
      LogExporter.encode(
        lines,
        LogExportFormat.json,
        containerName: 'web',
        exportedAt: DateTime.utc(2026, 12, 4, 10, 0, 5),
      ),
    ) as Map<String, dynamic>;

    expect(decoded['container'], 'web');
    expect(decoded['exported_at'], '2026-12-04T10:00:05.000Z');
    expect(decoded['line_count'], 2);
    expect((decoded['lines'] as List).first, {
      'timestamp': '2026-12-04T10:00:00.000Z',
      'stream': 'stdout',
      'message': 'server started',
    });
    expect((decoded['lines'] as List).last, {
      'timestamp': null,
      'stream': 'stderr',
      'message': 'connection refused',
    });
  });

  group('LogExporter fileName', () {
    test('slugifies the container name and stamps the export time', () {
      expect(
        LogExporter.fileName(
          containerName: 'My Web/App',
          format: LogExportFormat.text,
          exportedAt: DateTime(2026, 12, 4, 9, 5, 3),
        ),
        'dockyard-my-web-app-20261204-090503.log',
      );
      expect(
        LogExporter.fileName(
          containerName: 'api',
          format: LogExportFormat.json,
          exportedAt: DateTime(2026, 12, 4, 9, 5, 3),
        ),
        'dockyard-api-20261204-090503.json',
      );
    });

    test('falls back to a generic name when the slug is empty', () {
      expect(
        LogExporter.fileName(
          containerName: '...',
          format: LogExportFormat.text,
          exportedAt: DateTime(2026, 12, 4, 9, 5, 3),
        ),
        'dockyard-container-20261204-090503.log',
      );
    });
  });

  test(
    'save writes the file and adds a suffix instead of overwriting',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dockyard-log-export-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final first = await LogExporter.save(
        content: 'first export',
        containerName: 'web',
        format: LogExportFormat.text,
        exportedAt: DateTime(2026, 12, 4, 9, 5, 3),
        directory: directory,
      );
      final second = await LogExporter.save(
        content: 'second export',
        containerName: 'web',
        format: LogExportFormat.text,
        exportedAt: DateTime(2026, 12, 4, 9, 5, 3),
        directory: directory,
      );

      expect(await first.readAsString(), 'first export');
      expect(await second.readAsString(), 'second export');
      expect(first.path, endsWith('dockyard-web-20261204-090503.log'));
      expect(second.path, endsWith('dockyard-web-20261204-090503-2.log'));
    },
  );
}
