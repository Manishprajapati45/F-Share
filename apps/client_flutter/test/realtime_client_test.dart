import 'dart:convert';
import 'dart:io';

import 'package:client_flutter/core/services/cloud_api_client.dart';
import 'package:client_flutter/core/services/transfer_realtime_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buildWebSocketUri converts http/https cleanly', () {
    expect(
      TransferRealtimeClient.buildWebSocketUri('http://localhost:8000', 'abc')
          .toString(),
      'ws://localhost:8000/api/v1/transfers/abc/events',
    );
    expect(
      TransferRealtimeClient.buildWebSocketUri('https://drop.example.com/', 'abc')
          .toString(),
      'wss://drop.example.com/api/v1/transfers/abc/events',
    );
  });

  test('TransferRealtimeClient receives live WebSocket events and falls back to polling', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    var rejectWs = false;
    server.listen((req) async {
      if (req.uri.path == '/api/v1/transfers/t-ws/events' && !rejectWs) {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.add(jsonEncode({
          'type': 'transfer.snapshot',
          'transfer_id': 't-ws',
          'data': {'status': 'ready'},
        }));
        ws.add(jsonEncode({
          'type': 'transfer.progress',
          'transfer_id': 't-ws',
          'data': {
            'phase': 'downloading',
            'bytes_transferred': 50,
            'total_bytes': 100,
            'progress': 0.5,
          },
        }));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await ws.close();
      } else if (req.uri.path == '/api/v1/transfers/t-ws') {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'transfer_id': 't-ws',
          'role': 'sender',
          'sender_label': 'Mac',
          'mode': 'cloud',
          'status': 'accepted',
          'max_downloads': 5,
          'download_count': 1,
          'file_count': 1,
          'requires_password': false,
          'password_verified': true,
          'expires_at': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'created_at': DateTime.now().toIso8601String(),
          'files': [],
          'events': [],
        }));
        await req.response.close();
      } else {
        req.response.statusCode = 403;
        await req.response.close();
      }
    });

    final baseUrl = 'http://127.0.0.1:${server.port}';
    final apiClient = CloudApiClient(baseUrl: baseUrl);
    final realtime = TransferRealtimeClient(
      apiClient: apiClient,
      pollInterval: const Duration(milliseconds: 50),
    );
    addTearDown(realtime.dispose);

    final modes = <RealtimeTransportMode>[];
    final events = <TransferRealtimeEvent>[];

    await realtime.connect(
      transferId: 't-ws',
      token: 'tok-1',
      onEvent: events.add,
      onModeChanged: modes.add,
    );

    // Wait for WS events + close -> automatic polling fallback
    await Future<void>.delayed(const Duration(milliseconds: 450));

    expect(modes, contains(RealtimeTransportMode.websocket));
    expect(modes, contains(RealtimeTransportMode.polling));
    expect(events.any((e) => e.type == 'transfer.snapshot'), isTrue);
    expect(
      events.any((e) => e.type == 'transfer.progress' && e.progress == 0.5),
      isTrue,
    );
    expect(events.any((e) => e.type == 'transfer.poll'), isTrue);

    // Direct connection failure immediately activates polling
    rejectWs = true;
    final pollEvents = <TransferRealtimeEvent>[];
    final pollModes = <RealtimeTransportMode>[];
    await realtime.connect(
      transferId: 't-ws',
      token: 'tok-1',
      onEvent: pollEvents.add,
      onModeChanged: pollModes.add,
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(pollModes, contains(RealtimeTransportMode.polling));
    expect(pollEvents.any((e) => e.type == 'transfer.poll'), isTrue);
  });
}
