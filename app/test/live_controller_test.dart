import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dockyard/core/config/settings.dart';
import 'package:dockyard/core/network/api_client.dart';
import 'package:dockyard/core/state/live_controller.dart';
import 'package:dockyard/core/state/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('applies process lists from WebSocket snapshots and events', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final receivedSnapshot = Completer<void>();
    final receivedUpdate = Completer<void>();
    server.listen((request) async {
      if (request.uri.path == '/api/v1/auth/login') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'token': 'session-token',
            'expires_at': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          }),
        );
        await request.response.close();
        return;
      }

      if (request.uri.path == '/api/v1/ws') {
        final socket = await WebSocketTransformer.upgrade(request);
        socket
          ..add(
            jsonEncode({
              'type': 'snapshot',
              'data': {
                'processes': [
                  {
                    'pid': 42,
                    'user': 'dockyard',
                    'command': 'first',
                    'runtime_seconds': 1,
                    'cpu_percent': 2,
                    'memory_bytes': 3,
                    'memory_percent': 4,
                  },
                ],
              },
            }),
          )
          ..add(
            jsonEncode({
              'type': 'processes',
              'data': [
                {
                  'pid': 43,
                  'user': 'dockyard',
                  'command': 'updated',
                  'runtime_seconds': 5,
                  'cpu_percent': 6,
                  'memory_bytes': 7,
                  'memory_percent': 8,
                },
              ],
            }),
          );
        return;
      }

      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });

    final settings = DockyardSettings(
      serverUrl: 'http://${server.address.address}:${server.port}',
      adminToken: '0123456789abcdef',
    );
    final api = ApiClient(settings: settings);
    final controller = LiveController(api, settings);
    controller.addListener((state) {
      if (state.processes.length != 1) return;
      if (state.processes.first.pid == 42 && !receivedSnapshot.isCompleted) {
        receivedSnapshot.complete();
      }
      if (state.processes.first.pid == 43 && !receivedUpdate.isCompleted) {
        receivedUpdate.complete();
      }
    });
    addTearDown(() async {
      controller.dispose();
      api.close();
      await server.close(force: true);
    });

    controller.start();
    await receivedSnapshot.future.timeout(const Duration(seconds: 5));
    expect(controller.state.processes.single.pid, 42);
    await receivedUpdate.future.timeout(const Duration(seconds: 5));

    expect(controller.state.processes, hasLength(1));
    expect(controller.state.processes.single.pid, 43);
    expect(controller.state.processes.single.command, 'updated');
  });

  test('refresh keeps metrics when Docker is unavailable', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>{};
    server.listen((request) async {
      paths.add(request.uri.path);
      request.response.headers.contentType = ContentType.json;

      switch (request.uri.path) {
        case '/api/v1/auth/login':
          request.response.write(
            jsonEncode({
              'token': 'session-token',
              'expires_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(hours: 1))
                  .toIso8601String(),
            }),
          );
        case '/api/v1/containers':
          request.response.statusCode = HttpStatus.badGateway;
          request.response.write(
            jsonEncode({
              'error': {
                'code': 'docker_unavailable',
                'message': 'could not reach the Docker Engine',
              },
            }),
          );
        case '/api/v1/metrics/history':
          request.response.write(
            jsonEncode({
              'samples': [
                {
                  'timestamp': '2026-12-01T12:00:00Z',
                  'cpu_percent': 12,
                  'cpu_count': 4,
                  'memory': {'percent': 30},
                  'disk': {'percent': 40},
                },
              ],
            }),
          );
        case '/api/v1/containers/stats':
          request.response.write(jsonEncode({'stats': <Object>[]}));
        case '/api/v1/processes':
          request.response.write(
            jsonEncode({
              'processes': [
                {
                  'pid': 42,
                  'user': 'dockyard',
                  'command': 'worker',
                  'runtime_seconds': 1,
                  'cpu_percent': 2,
                  'memory_bytes': 3,
                  'memory_percent': 4,
                },
              ],
            }),
          );
        default:
          request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final settings = DockyardSettings(
      serverUrl: 'http://${server.address.address}:${server.port}',
      adminToken: '0123456789abcdef',
    );
    final api = ApiClient(settings: settings);
    final controller = LiveController(
      api,
      settings,
      initialState: const LiveState(configured: true, status: LiveStatus.live),
    );
    addTearDown(() async {
      controller.dispose();
      api.close();
      await server.close(force: true);
    });

    await controller.refresh().timeout(const Duration(seconds: 5));

    expect(controller.state.history, hasLength(1));
    expect(controller.state.history.single.cpuPercent, 12);
    expect(controller.state.processes.single.pid, 42);
    expect(controller.state.containers, isEmpty);
    expect(controller.state.message, isNull);
    expect(
      paths,
      containsAll([
        '/api/v1/containers',
        '/api/v1/metrics/history',
        '/api/v1/containers/stats',
        '/api/v1/processes',
      ]),
    );
  });
}
