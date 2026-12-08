import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dockyard/core/config/settings.dart';
import 'package:dockyard/core/network/api_client.dart';
import 'package:dockyard/core/state/live_controller.dart';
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
}
