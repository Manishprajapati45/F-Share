import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/transfer_models.dart';
import '../utils/file_hasher.dart';
import '../utils/formatters.dart';
import 'lan_tls_identity.dart';

class IncomingLanSession {
  IncomingLanSession({
    required this.sessionId,
    required this.senderId,
    required this.senderName,
    required this.files,
    required this.createdAt,
  });

  final String sessionId;
  final String senderId;
  final String senderName;
  final List<TransferFileItem> files;
  final DateTime createdAt;

  TransferStatus status = TransferStatus.awaitingAcceptance;
  String? authToken;
  String? saveDirectory;
  final Set<String> completedFileIds = {};
  double bytesPerSecond = 0;

  int get totalBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);
  int get transferredBytes =>
      files.fold(0, (sum, f) => sum + f.bytesTransferred);
}

/// Embedded HTTPS server receiving direct LAN transfers after explicit approval.
class LocalLanServer {
  LocalLanServer({
    required this.deviceId,
    required this.deviceName,
    required this.platformName,
    required this.tlsIdentity,
    required this.saveDirectoryProvider,
    this.onFileCompletedPersist,
  });

  final String deviceId;
  String deviceName;
  final String platformName;
  final LanTlsIdentity tlsIdentity;
  final Future<String> Function() saveDirectoryProvider;
  final Future<String?> Function(
    String stagedPath,
    String fileName,
    String? relativePath,
    String mimeType,
  )? onFileCompletedPersist;

  static const int _maxPendingSessions = 20;
  static const int _maxPrepareBodyBytes = 256 * 1024;

  HttpServer? _server;
  final Map<String, IncomingLanSession> _sessions = {};
  final Map<String, Completer<void>> _activeUploadLocks = {};
  final StreamController<List<IncomingLanSession>> _sessionsController =
      StreamController<List<IncomingLanSession>>.broadcast();
  final void Function(String sessionId, int fileIndex, int bytesReceived)?
      onReceiveProgress = null;

  void Function(IncomingLanSession session)? onSessionUpdated;

  bool get isRunning => _server != null;
  int? get boundPort => _server?.port;
  List<IncomingLanSession> get pendingAndActiveSessions =>
      List.unmodifiable(_sessions.values);
  Stream<List<IncomingLanSession>> get watchSessions =>
      _sessionsController.stream;

  Future<int> start({
    InternetAddress? bindAddress,
    int port = 53318,
  }) async {
    if (_server != null) return _server!.port;

    final context = tlsIdentity.toSecurityContext();
    HttpServer server;
    if (bindAddress != null) {
      server = await HttpServer.bindSecure(bindAddress, port, context);
    } else {
      try {
        server = await HttpServer.bindSecure(
          InternetAddress.anyIPv6,
          port,
          context,
          v6Only: false,
        );
      } on SocketException {
        server = await HttpServer.bindSecure(
          InternetAddress.anyIPv4,
          port,
          context,
        );
      }
    }
    _server = server;
    server.listen(_handleRequest);
    return server.port;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> acceptSession(String sessionId) async {
    final session = _sessions[sessionId];
    if (session == null) return;
    session.saveDirectory ??= await saveDirectoryProvider();
    session.authToken ??= _generateRandomToken();
    session.status = TransferStatus.transferring;
    _notifySessions(session);
  }

  void rejectSession(String sessionId) {
    final session = _sessions[sessionId];
    if (session == null) return;
    session.status = TransferStatus.rejected;
    session.authToken = null;
    _notifySessions(session);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/lan/v1/info') {
        await _sendJson(request.response, HttpStatus.ok, {
          'device_id': deviceId,
          'alias': deviceName,
          'platform': platformName,
          'fingerprint': tlsIdentity.fingerprintSha256,
        });
        return;
      }

      if (request.method == 'POST' && path == '/lan/v1/prepare') {
        await _handlePrepare(request);
        return;
      }

      final decisionMatch =
          RegExp(r'^/lan/v1/sessions/([^/]+)/decision$').firstMatch(path);
      if (request.method == 'GET' && decisionMatch != null) {
        final sessionId = decisionMatch.group(1)!;
        final session = _sessions[sessionId];
        if (session == null) {
          await _sendJson(request.response, HttpStatus.notFound, {
            'error': 'session_not_found',
          });
          return;
        }
        final decisionStr = switch (session.status) {
          TransferStatus.awaitingAcceptance => 'pending',
          TransferStatus.rejected => 'rejected',
          TransferStatus.cancelled => 'rejected',
          _ => 'accepted',
        };
        await _sendJson(request.response, HttpStatus.ok, {
          'session_id': session.sessionId,
          'status': decisionStr,
          if (decisionStr == 'accepted' && session.authToken != null)
            'token': session.authToken,
        });
        return;
      }

      final statusMatch =
          RegExp(r'^/lan/v1/sessions/([^/]+)/status$').firstMatch(path);
      if (request.method == 'GET' && statusMatch != null) {
        final sessionId = statusMatch.group(1)!;
        await _handleFileStatus(request, sessionId);
        return;
      }

      final uploadMatch =
          RegExp(r'^/lan/v1/sessions/([^/]+)/upload$').firstMatch(path);
      if (request.method == 'POST' && uploadMatch != null) {
        final sessionId = uploadMatch.group(1)!;
        await _handleUpload(request, sessionId);
        return;
      }

      await _sendJson(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    } catch (e) {
      try {
        await _sendJson(request.response, HttpStatus.internalServerError, {
          'error': 'internal_error',
          'message': e.toString(),
        });
      } catch (_) {}
    }
  }

  Future<void> _handlePrepare(HttpRequest request) async {
    if (_sessions.values
            .where((s) => s.status == TransferStatus.awaitingAcceptance)
            .length >=
        _maxPendingSessions) {
      await _sendJson(request.response, HttpStatus.tooManyRequests, {
        'error': 'too_many_pending_sessions',
      });
      return;
    }

    final chunks = <int>[];
    await for (final chunk in request) {
      chunks.addAll(chunk);
      if (chunks.length > _maxPrepareBodyBytes) {
        request.response.persistentConnection = false;
        await _sendJson(request.response, HttpStatus.requestEntityTooLarge, {
          'error': 'prepare_payload_too_large',
        });
        return;
      }
    }
    final bodyText = utf8.decode(chunks);
    final json = jsonDecode(bodyText) as Map<String, dynamic>;
    final sessionId = json['session_id'] as String? ?? _generateRandomToken();
    final senderId = json['sender_id'] as String? ?? 'unknown';
    final senderName = json['sender_name'] as String? ?? 'Nearby Device';
    final rawFiles = (json['files'] as List<dynamic>? ?? const []);

    if (rawFiles.isEmpty) {
      await _sendJson(request.response, HttpStatus.badRequest, {
        'error': 'no_files',
      });
      return;
    }

    final files = <TransferFileItem>[];
    for (final item in rawFiles) {
      final m = item as Map<String, dynamic>;
      final rawId = (m['id'] ?? m['file_id'])?.toString().trim();
      final rawSize = m['size_bytes'];
      if (rawId == null || rawId.isEmpty || rawSize is! int || rawSize < 0) {
        await _sendJson(request.response, HttpStatus.badRequest, {
          'error': 'invalid_file_entry',
        });
        return;
      }
      final safeName = sanitizeFileName(m['name'] as String? ?? 'file');
      final safeRelPath = sanitizeRelativePath(m['relative_path'] as String?);
      files.add(
        TransferFileItem(
          id: rawId,
          name: safeName,
          relativePath: safeRelPath,
          sizeBytes: rawSize,
          mimeType: m['mime_type'] as String? ?? 'application/octet-stream',
          sha256: m['sha256'] as String?,
          isRisky: isRiskyFileName(safeName),
        ),
      );
    }

    final session = IncomingLanSession(
      sessionId: sessionId,
      senderId: senderId,
      senderName: senderName,
      files: files,
      createdAt: DateTime.now(),
    );
    _sessions[sessionId] = session;
    _notifySessions(session);

    await _sendJson(request.response, HttpStatus.accepted, {
      'session_id': sessionId,
      'status': 'pending',
    });
  }

  Future<String> _resolveDestinationPath(
    String saveDir,
    TransferFileItem fileMeta,
  ) async {
    final safeRel = sanitizeRelativePath(fileMeta.relativePath);
    if (safeRel != null && safeRel.isNotEmpty) {
      final nativeRel = safeRel.replaceAll('/', Platform.pathSeparator);
      final full = '$saveDir${Platform.pathSeparator}$nativeRel';
      await File(full).parent.create(recursive: true);
      return full;
    }
    await Directory(saveDir).create(recursive: true);
    return '$saveDir${Platform.pathSeparator}${fileMeta.name}';
  }

  Future<void> _handleFileStatus(HttpRequest request, String sessionId) async {
    final session = _sessions[sessionId];
    if (session == null) {
      await _sendJson(request.response, HttpStatus.notFound, {
        'error': 'session_not_found',
      });
      return;
    }

    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final expected = 'Bearer ${session.authToken}';
    if (session.authToken == null || !_constantTimeEquals(auth, expected)) {
      await _sendJson(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }

    final fileId = request.uri.queryParameters['file_id'];
    final fileIdx = session.files.indexWhere((f) => f.id == fileId);
    if (fileIdx == -1) {
      await _sendJson(request.response, HttpStatus.badRequest, {
        'error': 'unknown_file',
      });
      return;
    }

    final fileMeta = session.files[fileIdx];
    final lockKey = '$sessionId:${fileMeta.id}';
    while (_activeUploadLocks.containsKey(lockKey)) {
      await _activeUploadLocks[lockKey]!.future;
    }

    final completed = session.completedFileIds.contains(fileMeta.id);
    if (completed) {
      await _sendJson(request.response, HttpStatus.ok, {
        'file_id': fileMeta.id,
        'bytes_received': fileMeta.sizeBytes,
        'completed': true,
      });
      return;
    }

    final saveDir = session.saveDirectory ?? await saveDirectoryProvider();
    final destPath = await _resolveDestinationPath(saveDir, fileMeta);
    final partFile = File('$destPath.part');
    final existingLen = await partFile.exists() ? await partFile.length() : 0;
    await _sendJson(request.response, HttpStatus.ok, {
      'file_id': fileMeta.id,
      'bytes_received': existingLen.clamp(0, fileMeta.sizeBytes),
      'completed': false,
    });
  }

  Future<void> _handleUpload(HttpRequest request, String sessionId) async {
    final session = _sessions[sessionId];
    if (session == null) {
      await _sendJson(request.response, HttpStatus.notFound, {
        'error': 'session_not_found',
      });
      return;
    }

    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final expected = 'Bearer ${session.authToken}';
    if (session.authToken == null || !_constantTimeEquals(auth, expected)) {
      await _sendJson(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }

    if (session.status != TransferStatus.transferring &&
        session.status != TransferStatus.paused) {
      await _sendJson(request.response, HttpStatus.forbidden, {
        'error': 'not_accepted',
      });
      return;
    }
    if (session.status == TransferStatus.paused) {
      session.status = TransferStatus.transferring;
      _notifySessions(session);
    }

    final fileId = request.uri.queryParameters['file_id'];
    final fileIdx = session.files.indexWhere((f) => f.id == fileId);
    if (fileIdx == -1) {
      await _sendJson(request.response, HttpStatus.badRequest, {
        'error': 'unknown_file',
      });
      return;
    }

    final fileMeta = session.files[fileIdx];
    final lockKey = '$sessionId:${fileMeta.id}';
    while (_activeUploadLocks.containsKey(lockKey)) {
      await _activeUploadLocks[lockKey]!.future;
    }
    final uploadLock = Completer<void>();
    _activeUploadLocks[lockKey] = uploadLock;

    try {
      final saveDir = session.saveDirectory ?? await saveDirectoryProvider();
      final destPath = await _resolveDestinationPath(saveDir, fileMeta);
      final partFile = File('$destPath.part');

      final requestedOffset =
          int.tryParse(request.headers.value('x-file-offset') ?? '0') ?? 0;
      final existingLen = await partFile.exists() ? await partFile.length() : 0;
      final canAppend = requestedOffset > 0 && existingLen == requestedOffset;
      var received = canAppend ? requestedOffset : 0;

      final sink = partFile.openWrite(
        mode: canAppend ? FileMode.append : FileMode.write,
      );
      var speedLastBytes = received;
      var speedLastTime = DateTime.now();

      try {
        await for (final chunk in request) {
          sink.add(chunk);
          received += chunk.length;
          session.files[fileIdx] =
              session.files[fileIdx].copyWith(bytesTransferred: received);

          final now = DateTime.now();
          final elapsedMs = now.difference(speedLastTime).inMilliseconds;
          if (elapsedMs >= 200) {
            final delta = received - speedLastBytes;
            final instBps = delta * 1000 / elapsedMs;
            session.bytesPerSecond = session.bytesPerSecond <= 0
                ? instBps
                : (session.bytesPerSecond * 0.65) + (instBps * 0.35);
            speedLastBytes = received;
            speedLastTime = now;
          }
          _notifySessions(session);
        }
        await sink.flush();
        await sink.close();
      } catch (e) {
        await sink.flush();
        await sink.close();
        // Preserve .part file on network drops so sender can resume from offset
        session.status = TransferStatus.paused;
        _notifySessions(session);
        try {
          await _sendJson(request.response, HttpStatus.badRequest, {
            'error': 'stream_interrupted',
            'bytes_received': received,
          });
        } catch (_) {}
        return;
      }

      final actualSha = await computeFileSha256(partFile.path);
      final sizeMatches = received == fileMeta.sizeBytes;
      final hashMatches = fileMeta.sha256 == null ||
          actualSha.toLowerCase() == fileMeta.sha256!.toLowerCase();

      if (!sizeMatches || !hashMatches) {
        if (await partFile.exists()) await partFile.delete();
        session.status = TransferStatus.failed;
        _notifySessions(session);
        await _sendJson(request.response, HttpStatus.unprocessableEntity, {
          'error': 'integrity_verification_failed',
        });
        return;
      }

      String finalSavedPath = destPath;
      if (onFileCompletedPersist != null) {
        final exported = await onFileCompletedPersist!(
          partFile.path,
          fileMeta.name,
          fileMeta.relativePath,
          fileMeta.mimeType,
        );
        if (exported != null && exported.isNotEmpty) {
          finalSavedPath = exported;
          if (await partFile.exists()) {
            await partFile.delete();
          }
        } else {
          final targetFile = File(destPath);
          if (await targetFile.exists()) await targetFile.delete();
          await partFile.rename(destPath);
        }
      } else {
        final targetFile = File(destPath);
        if (await targetFile.exists()) await targetFile.delete();
        await partFile.rename(destPath);
      }

      session.files[fileIdx] = session.files[fileIdx].copyWith(
        bytesTransferred: received,
        localPath: finalSavedPath,
        sha256: actualSha,
      );
      session.completedFileIds.add(fileMeta.id);

      if (session.completedFileIds.length == session.files.length) {
        session.status = TransferStatus.completed;
      }
      _notifySessions(session);

      await _sendJson(request.response, HttpStatus.ok, {
        'file_id': fileMeta.id,
        'bytes_received': received,
        'sha256': actualSha,
        'status': 'verified',
      });
    } finally {
      _activeUploadLocks.remove(lockKey);
      if (!uploadLock.isCompleted) {
        uploadLock.complete();
      }
    }
  }

  void _notifySessions(IncomingLanSession session) {
    if (!_sessionsController.isClosed) {
      _sessionsController.add(List.unmodifiable(_sessions.values));
    }
    onSessionUpdated?.call(session);
  }

  Future<void> _sendJson(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  static String _generateRandomToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> dispose() async {
    await stop();
    await _sessionsController.close();
  }
}
