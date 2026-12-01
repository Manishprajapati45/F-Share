import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'cloud_api_client.dart';

enum RealtimeTransportMode {
  disconnected,
  websocket,
  polling,
}

class TransferRealtimeEvent {
  const TransferRealtimeEvent({
    required this.type,
    this.status,
    this.event,
    this.phase,
    this.bytesTransferred,
    this.totalBytes,
    this.progress,
    this.downloadCount,
  });

  final String type;
  final String? status;
  final String? event;
  final String? phase;
  final int? bytesTransferred;
  final int? totalBytes;
  final double? progress;
  final int? downloadCount;

  factory TransferRealtimeEvent.fromJson(Map<String, dynamic> json) {
    final data = (json['data'] as Map<String, dynamic>?) ?? const {};
    return TransferRealtimeEvent(
      type: json['type'] as String? ?? 'unknown',
      status: data['status'] as String?,
      event: data['event'] as String?,
      phase: data['phase'] as String?,
      bytesTransferred: data['bytes_transferred'] as int?,
      totalBytes: data['total_bytes'] as int?,
      progress: (data['progress'] as num?)?.toDouble(),
      downloadCount: data['download_count'] as int?,
    );
  }
}

typedef WebSocketConnector = WebSocketChannel Function(
  Uri uri,
  Map<String, dynamic> headers,
);

/// Subscribes to authenticated WebSocket transfer events and falls back to HTTP
/// polling automatically if WebSockets are blocked or drop.
class TransferRealtimeClient {
  TransferRealtimeClient({
    required this.apiClient,
    WebSocketConnector? connector,
    this.pollInterval = const Duration(seconds: 3),
  }) : _connector = connector ??
            ((uri, headers) => IOWebSocketChannel.connect(uri, headers: headers));

  final CloudApiClient apiClient;
  final WebSocketConnector _connector;
  final Duration pollInterval;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _pollTimer;
  Timer? _pingTimer;
  bool _disposed = false;

  RealtimeTransportMode _mode = RealtimeTransportMode.disconnected;
  RealtimeTransportMode get mode => _mode;

  static Uri buildWebSocketUri(String httpBaseUrl, String transferId) {
    final parsed = Uri.parse(httpBaseUrl);
    final wsScheme = parsed.scheme == 'https' ? 'wss' : 'ws';
    final basePath =
        parsed.path.endsWith('/') ? parsed.path.substring(0, parsed.path.length - 1) : parsed.path;
    return parsed.replace(
      scheme: wsScheme,
      path: '$basePath/api/v1/transfers/$transferId/events',
    );
  }

  Future<void> connect({
    required String transferId,
    required String token,
    required void Function(TransferRealtimeEvent event) onEvent,
    required void Function(RealtimeTransportMode mode) onModeChanged,
  }) async {
    await disconnect();
    if (_disposed) return;

    final wsUri = buildWebSocketUri(apiClient.baseUrl, transferId);
    try {
      final channel = _connector(wsUri, {'Authorization': 'Bearer $token'});
      _channel = channel;
      await channel.ready;
      if (_disposed) {
        await channel.sink.close();
        return;
      }

      _mode = RealtimeTransportMode.websocket;
      onModeChanged(_mode);

      _wsSub = channel.stream.listen(
        (raw) {
          if (raw is! String) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) {
              onEvent(TransferRealtimeEvent.fromJson(decoded));
            }
          } catch (_) {}
        },
        onError: (_) {
          _startPollingFallback(
            transferId: transferId,
            token: token,
            onEvent: onEvent,
            onModeChanged: onModeChanged,
          );
        },
        onDone: () {
          if (!_disposed && _mode == RealtimeTransportMode.websocket) {
            _startPollingFallback(
              transferId: transferId,
              token: token,
              onEvent: onEvent,
              onModeChanged: onModeChanged,
            );
          }
        },
      );

      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _channel?.sink.add('ping');
        } catch (_) {}
      });
    } catch (_) {
      _startPollingFallback(
        transferId: transferId,
        token: token,
        onEvent: onEvent,
        onModeChanged: onModeChanged,
      );
    }
  }

  void _startPollingFallback({
    required String transferId,
    required String token,
    required void Function(TransferRealtimeEvent event) onEvent,
    required void Function(RealtimeTransportMode mode) onModeChanged,
  }) {
    if (_disposed) return;
    _pingTimer?.cancel();
    _pingTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    _channel = null;

    if (_mode != RealtimeTransportMode.polling) {
      _mode = RealtimeTransportMode.polling;
      onModeChanged(_mode);
    }

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) async {
      if (_disposed) return;
      try {
        final session = await apiClient.inspectTransfer(
          transferId: transferId,
          token: token,
        );
        onEvent(
          TransferRealtimeEvent(
            type: 'transfer.poll',
            status: session.status.name,
            downloadCount: session.downloadCount,
          ),
        );
      } catch (_) {}
    });
  }

  Future<void> disconnect() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _wsSub?.cancel();
    _wsSub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _mode = RealtimeTransportMode.disconnected;
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
  }
}
