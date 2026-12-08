import 'dart:convert';

import 'package:dockyard/core/config/settings.dart';
import 'package:dockyard/core/models/container.dart';
import 'package:dockyard/core/models/host_process.dart';
import 'package:dockyard/core/network/api_client.dart';
import 'package:dockyard/core/network/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _token = '0123456789abcdef0123456789abcdef';

DockyardSettings _settings({String url = 'http://daemon.test:8080'}) =>
    DockyardSettings(serverUrl: url, adminToken: _token);

http.Response _json(Object body, int status) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('exchanges the admin token and lists containers', () async {
    final requests = <http.Request>[];
    final mock = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/auth/login') {
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {'token': _token});
        return _json({
          'token': 'jwt-1',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      if (request.url.path == '/api/v1/containers') {
        expect(request.headers['Authorization'], 'Bearer jwt-1');
        return _json({
          'containers': [
            {
              'id': 'abc',
              'name': 'traefik',
              'image': 'traefik:v3',
              'state': 'running',
              'status': 'Up 1 hour',
              'created': 1710000000,
              'ports': <Object>[],
            },
          ],
        }, 200);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });

    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    final containers = await api.listContainers();
    expect(containers, hasLength(1));
    expect(containers.single.name, 'traefik');
    expect(requests, hasLength(2));
  });

  test('fetches container stats', () async {
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _json({
          'token': 'jwt-1',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      if (request.url.path == '/api/v1/containers/stats') {
        expect(request.headers['Authorization'], 'Bearer jwt-1');
        return _json({
          'stats': [
            {
              'container_id': 'abc',
              'timestamp': '2026-12-01T12:00:00Z',
              'cpu_percent': 12.5,
              'memory_used_bytes': 1024,
              'memory_limit_bytes': 2048,
              'memory_percent': 50,
              'network_rx_bytes_per_second': 128,
              'network_tx_bytes_per_second': 64,
              'pids': 3,
            },
          ],
        }, 200);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });

    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    final stats = await api.containerStats();
    expect(stats, hasLength(1));
    expect(stats.single.containerId, 'abc');
    expect(stats.single.cpuPercent, 12.5);
    expect(stats.single.networkRxBytesPerSecond, 128);
  });

  test('fetches the latest process snapshot', () async {
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _json({
          'token': 'jwt-processes',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      if (request.url.path == '/api/v1/processes') {
        expect(request.headers['Authorization'], 'Bearer jwt-processes');
        return _json({
          'processes': [
            {
              'pid': 42,
              'user': 'dockyard',
              'command': 'worker --serve',
              'runtime_seconds': 12.5,
              'cpu_percent': 20,
              'memory_bytes': 4096,
              'memory_percent': 0.1,
            },
          ],
        }, 200);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });

    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    final processes = await api.listProcesses();
    expect(processes, hasLength(1));
    expect(processes.single, isA<HostProcess>());
    expect(processes.single.pid, 42);
    expect(processes.single.command, 'worker --serve');
    expect(processes.single.cpuPercent, 20);
    expect(processes.single.memoryBytes, 4096);
  });

  test('re-authenticates once after a 401', () async {
    var logins = 0;
    var containerCalls = 0;
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        logins++;
        return _json({
          'token': 'jwt-$logins',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      if (request.url.path == '/api/v1/containers') {
        containerCalls++;
        if (containerCalls == 1) {
          return _json({
            'error': {'code': 'unauthorized', 'message': 'expired'},
          }, 401);
        }
        expect(request.headers['Authorization'], 'Bearer jwt-2');
        return _json({'containers': <Object>[]}, 200);
      }
      fail('Unexpected request: ${request.url}');
    });

    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    expect(await api.listContainers(), isEmpty);
    expect(logins, 2);
    expect(containerCalls, 2);
  });

  test('surfaces daemon error messages', () async {
    final mock = MockClient(
      (_) async => _json({
        'error': {'code': 'unauthorized', 'message': 'invalid admin token'},
      }, 401),
    );
    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    await expectLater(
      api.listContainers(),
      throwsA(
        isA<ApiException>()
            .having((error) => error.message, 'message', 'invalid admin token')
            .having((error) => error.code, 'code', 'unauthorized')
            .having((error) => error.statusCode, 'statusCode', 401),
      ),
    );
  });

  test('returns null when no metric sample exists yet', () async {
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _json({
          'token': 'jwt',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      return _json({
        'error': {'code': 'metrics_unavailable', 'message': 'not ready'},
      }, 503);
    });
    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    expect(await api.latestMetrics(), isNull);
  });

  test('posts container actions with the encoded identifier', () async {
    String? actionPath;
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _json({
          'token': 'jwt',
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }, 200);
      }
      actionPath = request.url.path;
      return _json({'status': 'ok'}, 200);
    });
    final api = ApiClient(settings: _settings(), httpClient: mock);
    addTearDown(api.close);

    await api.containerAction('a b', ContainerAction.start);
    expect(actionPath, '/api/v1/containers/a%20b/start');
  });

  test('streams container logs as newline-delimited JSON', () async {
    final mock = MockClient.streaming((request, _) async {
      if (request.url.path == '/api/v1/auth/login') {
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              jsonEncode({
                'token': 'jwt-logs',
                'expires_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              }),
            ),
          ),
          200,
        );
      }

      expect(request.url.path, '/api/v1/containers/web/logs');
      expect(request.url.queryParameters, {'tail': '25', 'follow': 'true'});
      expect(request.headers['Authorization'], 'Bearer jwt-logs');
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            '{"stream":"stdout","timestamp":"2026-10-31T12:00:00Z","message":"hello"}\n'
            '{"stream":"stderr","message":"oops"}\n',
          ),
        ),
        200,
        headers: {'content-type': 'application/x-ndjson'},
      );
    });

    final api = ApiClient(
      settings: _settings(),
      httpClient: mock,
      streamingClient: mock,
    );
    addTearDown(api.close);

    final lines = await api.streamLogs('web', tail: 25).toList();

    expect(lines, hasLength(2));
    expect(lines.first.message, 'hello');
    expect(lines.first.isStderr, isFalse);
    expect(lines.last.message, 'oops');
    expect(lines.last.isStderr, isTrue);
  });

  test('builds WebSocket URIs without putting credentials in the URL', () {
    final httpApi = ApiClient(
      settings: _settings(url: 'http://daemon.test:8080/dockyard/'),
    );
    addTearDown(httpApi.close);
    expect(
      httpApi.webSocketUri(),
      Uri.parse('ws://daemon.test:8080/dockyard/api/v1/ws'),
    );

    final httpsApi = ApiClient(
      settings: _settings(url: 'https://daemon.test:8443/dockyard'),
    );
    addTearDown(httpsApi.close);
    expect(
      httpsApi.webSocketUri(),
      Uri.parse('wss://daemon.test:8443/dockyard/api/v1/ws'),
    );
  });
}
