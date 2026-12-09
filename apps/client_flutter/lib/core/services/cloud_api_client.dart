import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/transfer_models.dart';
import '../utils/file_hasher.dart';
import '../utils/formatters.dart';

class CloudApiException implements Exception {
  CloudApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'CloudApiException($statusCode, $code): $message';
}

class TransferPausedException implements Exception {
  @override
  String toString() => 'Transfer paused by user.';
}

class TransferCancelToken {
  bool _cancelled = false;
  bool _paused = false;
  bool get isCancelled => _cancelled;
  bool get isPaused => _paused;
  void cancel() {
    _cancelled = true;
  }

  void pause() {
    _paused = true;
  }
}

class ResumeFileState {
  ResumeFileState({
    required this.fileId,
    required this.originalName,
    required this.relativePath,
    required this.sizeBytes,
    required this.strategy,
    required this.uploadStatus,
    required this.completedParts,
    required this.remainingParts,
    this.uploadId,
    this.partSizeBytes,
    this.singleUploadUrl,
  });

  final String fileId;
  final String originalName;
  final String? relativePath;
  final int sizeBytes;
  final String strategy;
  final String uploadStatus;
  final String? uploadId;
  final int? partSizeBytes;
  final List<({int partNumber, String etag})> completedParts;
  final List<({int partNumber, String uploadUrl})> remainingParts;
  final String? singleUploadUrl;
}

class RegisteredUploadInstruction {
  RegisteredUploadInstruction({
    required this.fileId,
    required this.originalName,
    required this.sizeBytes,
    required this.strategy,
    this.relativePath,
    this.uploadUrl,
    this.uploadId,
    this.partSizeBytes,
    this.parts = const [],
  });

  final String fileId;
  final String originalName;
  final String? relativePath;
  final int sizeBytes;
  final String strategy;
  final String? uploadUrl;
  final String? uploadId;
  final int? partSizeBytes;
  final List<({int partNumber, String uploadUrl})> parts;
}

class DownloadFileInstruction {
  DownloadFileInstruction({
    required this.fileId,
    required this.originalName,
    required this.sizeBytes,
    required this.mimeType,
    required this.sha256,
    required this.isRisky,
    required this.downloadUrl,
    this.relativePath,
  });

  final String fileId;
  final String originalName;
  final String? relativePath;
  final int sizeBytes;
  final String mimeType;
  final String? sha256;
  final bool isRisky;
  final String downloadUrl;
}

class CloudApiClient {
  CloudApiClient({
    required String baseUrl,
    http.Client? httpClient,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _client = httpClient ?? http.Client();

  String _baseUrl;
  final http.Client _client;

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String baseUrl) {
    _baseUrl = _normalizeBaseUrl(baseUrl);
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, dynamic> _decodeJsonOrThrow(http.Response response) {
    final dynamic decoded =
        response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw CloudApiException(
        statusCode: response.statusCode,
        code: 'invalid_response',
        message: 'Unexpected response payload from server.',
      );
    }
    if (response.statusCode >= 400) {
      final err = decoded['error'];
      if (err is Map<String, dynamic>) {
        throw CloudApiException(
          statusCode: response.statusCode,
          code: err['code']?.toString() ?? 'http_error',
          message: err['message']?.toString() ?? 'Request failed.',
        );
      }
      throw CloudApiException(
        statusCode: response.statusCode,
        code: 'http_${response.statusCode}',
        message: 'Request failed with status ${response.statusCode}.',
      );
    }
    return decoded;
  }

  Future<bool> checkHealth() async {
    try {
      final resp =
          await _client.get(_uri('/health')).timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return false;
      final body = _decodeJsonOrThrow(resp);
      return body['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  Future<({String email, int expiresInSeconds, String delivery, String? devOtp})>
      requestEmailOtp({
    required String email,
    String? displayName,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/auth/otp/request'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim().toLowerCase(),
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    return (
      email: data['email'] as String,
      expiresInSeconds: data['expires_in_seconds'] as int? ?? 600,
      delivery: data['delivery'] as String? ?? 'smtp',
      devOtp: data['dev_otp'] as String?,
    );
  }

  Future<AuthUserSession> verifyEmailOtp({
    required String email,
    required String otp,
    String? displayName,
    String? deviceId,
    String? deviceToken,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/auth/otp/verify'),
      headers: {
        'Content-Type': 'application/json',
        if (deviceId != null && deviceId.isNotEmpty) 'X-Device-ID': deviceId,
        if (deviceToken != null && deviceToken.isNotEmpty)
          'X-Device-Token': deviceToken,
      },
      body: jsonEncode({
        'email': email.trim().toLowerCase(),
        'otp': otp.trim(),
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    final user = data['user'] as Map<String, dynamic>;
    return AuthUserSession(
      userId: user['user_id'] as String,
      email: user['email'] as String,
      displayName: user['display_name'] as String,
      accessToken: data['access_token'] as String,
      expiresAt: DateTime.parse(data['expires_at'] as String),
    );
  }

  Future<({String deviceId, String deviceToken})> registerDevice({
    required String deviceName,
    required String platform,
    String? tlsFingerprint,
    String? appVersion,
    String? userToken,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/devices'),
      headers: {
        'Content-Type': 'application/json',
        if (userToken != null && userToken.isNotEmpty)
          'Authorization': 'Bearer $userToken',
      },
      body: jsonEncode({
        'device_name': deviceName,
        'platform': platform,
        if (tlsFingerprint != null && tlsFingerprint.isNotEmpty)
          'tls_fingerprint': tlsFingerprint,
        if (appVersion != null && appVersion.isNotEmpty)
          'app_version': appVersion,
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    return (
      deviceId: data['device_id'] as String,
      deviceToken: data['device_token'] as String,
    );
  }

  Future<void> updateDeviceMetadata({
    required String deviceId,
    required String deviceToken,
    String? deviceName,
    String? tlsFingerprint,
    String? appVersion,
  }) async {
    final resp = await _client.patch(
      _uri('/api/v1/devices/me'),
      headers: {
        'Content-Type': 'application/json',
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
      body: jsonEncode({
        if (deviceName != null && deviceName.isNotEmpty)
          'device_name': deviceName,
        if (tlsFingerprint != null && tlsFingerprint.isNotEmpty)
          'tls_fingerprint': tlsFingerprint,
        if (appVersion != null && appVersion.isNotEmpty)
          'app_version': appVersion,
      }),
    );
    _decodeJsonOrThrow(resp);
  }

  Future<void> sendDeviceHeartbeat({
    required String deviceId,
    required String deviceToken,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/devices/heartbeat'),
      headers: {
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
    );
    _decodeJsonOrThrow(resp);
  }

  Future<({String pairingId, String pairingCode, DateTime expiresAt})>
      requestPairing({
    required String deviceId,
    required String deviceToken,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/pairings/request'),
      headers: {
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
    );
    final data = _decodeJsonOrThrow(resp);
    return (
      pairingId: data['pairing_id'] as String,
      pairingCode: data['pairing_code'] as String,
      expiresAt: DateTime.parse(data['expires_at'] as String),
    );
  }

  Future<DevicePairingInfo> confirmPairing({
    required String deviceId,
    required String deviceToken,
    required String pairingCode,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/pairings/confirm'),
      headers: {
        'Content-Type': 'application/json',
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
      body: jsonEncode({'pairing_code': pairingCode.trim()}),
    );
    return _pairingFromJson(_decodeJsonOrThrow(resp));
  }

  Future<List<DevicePairingInfo>> listPairings({
    required String deviceId,
    required String deviceToken,
  }) async {
    final resp = await _client.get(
      _uri('/api/v1/pairings'),
      headers: {
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['pairings'] as List<dynamic>? ?? const [];
    return list
        .map((item) => _pairingFromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> revokePairing({
    required String deviceId,
    required String deviceToken,
    required String pairingId,
  }) async {
    final resp = await _client.delete(
      _uri('/api/v1/pairings/$pairingId'),
      headers: {
        'X-Device-ID': deviceId,
        'Authorization': 'Bearer $deviceToken',
      },
    );
    _decodeJsonOrThrow(resp);
  }

  DevicePairingInfo _pairingFromJson(Map<String, dynamic> data) {
    return DevicePairingInfo(
      pairingId: data['pairing_id'] as String,
      peerDeviceId: data['peer_device_id'] as String,
      deviceName: data['device_name'] as String,
      platform: data['platform'] as String,
      tlsFingerprint: data['tls_fingerprint'] as String?,
      isOnline: data['is_online'] as bool? ?? false,
      pairedAt: data['paired_at'] != null
          ? DateTime.parse(data['paired_at'] as String)
          : null,
      lastSeenAt: DateTime.parse(data['last_seen_at'] as String),
    );
  }

  Future<TransferSession> createTransfer({
    required String senderLabel,
    TransferMode mode = TransferMode.cloud,
    int ttlHours = 24,
    int maxDownloads = 5,
    bool enableShortCode = true,
    String? password,
    String? senderEmail,
    String? recipientEmail,
    String? userToken,
    String? deviceId,
    String? deviceToken,
  }) async {
    final trimmedPassword = password?.trim();
    final normalizedSenderEmail = senderEmail?.trim().toLowerCase();
    final normalizedRecipientEmail = recipientEmail?.trim().toLowerCase();
    final resp = await _client.post(
      _uri('/api/v1/transfers'),
      headers: {
        'Content-Type': 'application/json',
        if (userToken != null && userToken.isNotEmpty)
          'Authorization': 'Bearer $userToken',
        if (deviceId != null && deviceId.isNotEmpty) 'X-Device-ID': deviceId,
        if (deviceToken != null && deviceToken.isNotEmpty)
          'X-Device-Token': deviceToken,
      },
      body: jsonEncode({
        'sender_label': senderLabel,
        'mode': mode == TransferMode.hybrid ? 'hybrid' : 'cloud',
        'ttl_hours': ttlHours,
        'max_downloads': maxDownloads,
        'enable_short_code': enableShortCode,
        if (trimmedPassword != null && trimmedPassword.isNotEmpty)
          'password': trimmedPassword,
        if (normalizedSenderEmail != null && normalizedSenderEmail.isNotEmpty)
          'sender_email': normalizedSenderEmail,
        if (normalizedRecipientEmail != null &&
            normalizedRecipientEmail.isNotEmpty)
          'recipient_email': normalizedRecipientEmail,
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    final id = data['transfer_id'] as String;
    final recToken = data['recipient_token'] as String;
    final shortCodeExp = data['short_code_expires_at'] as String?;
    return TransferSession(
      id: id,
      direction: TransferDirection.send,
      mode: mode,
      peerName: data['sender_label'] as String,
      files: const [],
      status: TransferStatus.draft,
      createdAt: DateTime.parse(data['created_at'] as String),
      expiresAt: DateTime.parse(data['expires_at'] as String),
      senderToken: data['sender_token'] as String,
      recipientToken: recToken,
      maxDownloads: data['max_downloads'] as int? ?? maxDownloads,
      shareUrl: data['share_url'] as String? ?? '$_baseUrl/t/$id?token=$recToken',
      shortCode: data['short_code'] as String?,
      shortCodeExpiresAt:
          shortCodeExp != null ? DateTime.parse(shortCodeExp) : null,
      requiresPassword: data['requires_password'] as bool? ?? false,
      senderEmail: data['sender_email'] as String?,
      recipientEmail: data['recipient_email'] as String?,
    );
  }

  Future<List<EmailInboxTransfer>> fetchEmailInbox(
    String email, {
    String? userToken,
  }) async {
    final encoded = Uri.encodeQueryComponent(email.trim().toLowerCase());
    final resp = await _client.get(
      _uri('/api/v1/transfers/inbox?email=$encoded'),
      headers: {
        if (userToken != null && userToken.isNotEmpty)
          'Authorization': 'Bearer $userToken',
      },
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['transfers'] as List<dynamic>? ?? const [];
    return list.map((raw) {
      final item = raw as Map<String, dynamic>;
      final filesRaw = item['files'] as List<dynamic>? ?? const [];
      return EmailInboxTransfer(
        transferId: item['transfer_id'] as String,
        senderLabel: item['sender_label'] as String? ?? 'Sender',
        senderEmail: item['sender_email'] as String?,
        recipientEmail: item['recipient_email'] as String,
        status: item['status'] as String? ?? 'ready',
        fileCount: item['file_count'] as int? ?? filesRaw.length,
        totalBytes: item['total_bytes'] as int? ?? 0,
        requiresPassword: item['requires_password'] as bool? ?? false,
        recipientToken: item['recipient_token'] as String,
        expiresAt: DateTime.parse(item['expires_at'] as String),
        createdAt: DateTime.parse(item['created_at'] as String),
        files: filesRaw.map((fRaw) {
          final f = fRaw as Map<String, dynamic>;
          return TransferFileItem(
            id: f['file_id'] as String,
            name: sanitizeFileName(f['original_name'] as String),
            relativePath: sanitizeRelativePath(f['relative_path'] as String?),
            sizeBytes: f['size_bytes'] as int,
            mimeType: f['mime_type'] as String? ?? 'application/octet-stream',
            isRisky: f['is_risky'] as bool? ?? false,
          );
        }).toList(),
      );
    }).toList();
  }

  Future<({String transferId, String recipientToken, bool requiresPassword})>
      resolveShortCode(String shortCode) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/resolve-code'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'short_code': shortCode.trim()}),
    );
    final data = _decodeJsonOrThrow(resp);
    return (
      transferId: data['transfer_id'] as String,
      recipientToken: data['recipient_token'] as String,
      requiresPassword: data['requires_password'] as bool? ?? false,
    );
  }

  Future<List<RegisteredUploadInstruction>> registerFiles({
    required String transferId,
    required String senderToken,
    required List<TransferFileItem> files,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/files'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $senderToken',
      },
      body: jsonEncode({
        'files': [
          for (final file in files)
            {
              'filename': file.name,
              if (file.relativePath != null) 'relative_path': file.relativePath,
              'size_bytes': file.sizeBytes,
              'mime_type': file.mimeType,
              if (file.sha256 != null) 'sha256': file.sha256,
            },
        ],
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['files'] as List<dynamic>;
    return list.map((raw) {
      final item = raw as Map<String, dynamic>;
      final partsRaw = item['parts'] as List<dynamic>?;
      return RegisteredUploadInstruction(
        fileId: item['file_id'] as String,
        originalName: item['original_name'] as String,
        relativePath: item['relative_path'] as String?,
        sizeBytes: item['size_bytes'] as int,
        strategy: item['strategy'] as String,
        uploadUrl: item['upload_url'] as String?,
        uploadId: item['upload_id'] as String?,
        partSizeBytes: item['part_size_bytes'] as int?,
        parts: partsRaw == null
            ? const []
            : partsRaw
                .map((p) {
                  final pm = p as Map<String, dynamic>;
                  return (
                    partNumber: pm['part_number'] as int,
                    uploadUrl: pm['upload_url'] as String,
                  );
                })
                .toList(),
      );
    }).toList();
  }

  /// Streams a local file directly to an S3/MinIO presigned URL without loading it into RAM.
  Future<List<({int partNumber, String etag})>> uploadFileDirect({
    required RegisteredUploadInstruction instruction,
    required String filePath,
    required String contentType,
    required void Function(int bytesSent) onProgress,
    void Function(int partNumber, String etag, int sizeBytes)? onPartUploaded,
    Set<int> skipPartNumbers = const {},
    int initialSentBytes = 0,
    TransferCancelToken? cancelToken,
  }) async {
    final file = File(filePath);
    if (instruction.strategy == 'single_put') {
      final url = instruction.uploadUrl!;
      final req = http.StreamedRequest('PUT', Uri.parse(url));
      req.contentLength = instruction.sizeBytes;
      req.headers['Content-Type'] = contentType;

      var sent = 0;
      final sub = file.openRead().listen(
        (chunk) {
          if (cancelToken?.isCancelled ?? false) {
            req.sink.addError(StateError('Upload cancelled by user.'));
            return;
          }
          if (cancelToken?.isPaused ?? false) {
            req.sink.addError(TransferPausedException());
            return;
          }
          req.sink.add(chunk);
          sent += chunk.length;
          onProgress(sent);
        },
        onDone: req.sink.close,
        onError: req.sink.addError,
        cancelOnError: true,
      );

      try {
        final streamedResponse = await _client.send(req);
        await streamedResponse.stream.drain<void>();
        if (streamedResponse.statusCode < 200 ||
            streamedResponse.statusCode >= 300) {
          throw CloudApiException(
            statusCode: streamedResponse.statusCode,
            code: 'storage_upload_failed',
            message:
                'Direct storage upload failed (${streamedResponse.statusCode}).',
          );
        }
      } finally {
        await sub.cancel();
      }
      return const [];
    }

    // Multipart resumable part-by-part upload
    final partSize = instruction.partSizeBytes ?? (8 * 1024 * 1024);
    final completedParts = <({int partNumber, String etag})>[];
    var totalSent = initialSentBytes;
    if (totalSent > 0) {
      onProgress(totalSent.clamp(0, instruction.sizeBytes));
    }

    for (final part in instruction.parts) {
      if (skipPartNumbers.contains(part.partNumber)) {
        continue;
      }
      if (cancelToken?.isCancelled ?? false) {
        throw StateError('Upload cancelled by user.');
      }
      if (cancelToken?.isPaused ?? false) {
        throw TransferPausedException();
      }
      final start = (part.partNumber - 1) * partSize;
      final end = (start + partSize).clamp(0, instruction.sizeBytes);
      final partLength = end - start;

      String? etag;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (cancelToken?.isCancelled ?? false) {
          throw StateError('Upload cancelled by user.');
        }
        if (cancelToken?.isPaused ?? false) {
          throw TransferPausedException();
        }
        final req = http.StreamedRequest('PUT', Uri.parse(part.uploadUrl));
        req.contentLength = partLength;
        var partSent = 0;
        final sub = file.openRead(start, end).listen(
          (chunk) {
            if (cancelToken?.isPaused ?? false) {
              req.sink.addError(TransferPausedException());
              return;
            }
            req.sink.add(chunk);
            partSent += chunk.length;
            onProgress(totalSent + partSent);
          },
          onDone: req.sink.close,
          onError: req.sink.addError,
          cancelOnError: true,
        );

        try {
          final res = await _client.send(req);
          await res.stream.drain<void>();
          if (res.statusCode >= 200 && res.statusCode < 300) {
            etag = res.headers['etag'] ?? res.headers['ETag'];
            if (etag != null && etag.isNotEmpty) {
              break;
            }
          }
        } finally {
          await sub.cancel();
        }
        if (attempt == 2) {
          throw CloudApiException(
            statusCode: 502,
            code: 'multipart_part_failed',
            message: 'Failed to upload part ${part.partNumber} after retries.',
          );
        }
      }

      totalSent += partLength;
      completedParts.add((partNumber: part.partNumber, etag: etag!));
      onPartUploaded?.call(part.partNumber, etag, partLength);
    }
    return completedParts;
  }

  Future<void> recordUploadedPart({
    required String transferId,
    required String fileId,
    required String senderToken,
    required int partNumber,
    required String etag,
    required int sizeBytes,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/files/$fileId/parts'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $senderToken',
      },
      body: jsonEncode({
        'part_number': partNumber,
        'etag': etag,
        'size_bytes': sizeBytes,
      }),
    );
    _decodeJsonOrThrow(resp);
  }

  Future<List<ResumeFileState>> fetchResumeState({
    required String transferId,
    required String senderToken,
  }) async {
    final resp = await _client.get(
      _uri('/api/v1/transfers/$transferId/resume-state'),
      headers: {'Authorization': 'Bearer $senderToken'},
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['files'] as List<dynamic>? ?? const [];
    return list.map((raw) {
      final f = raw as Map<String, dynamic>;
      final completed = (f['completed_parts'] as List<dynamic>? ?? const [])
          .map((p) {
        final pm = p as Map<String, dynamic>;
        return (
          partNumber: pm['part_number'] as int,
          etag: pm['etag'] as String,
        );
      }).toList();
      final remaining = (f['remaining_parts'] as List<dynamic>? ?? const [])
          .map((p) {
        final pm = p as Map<String, dynamic>;
        return (
          partNumber: pm['part_number'] as int,
          uploadUrl: pm['upload_url'] as String,
        );
      }).toList();
      return ResumeFileState(
        fileId: f['file_id'] as String,
        originalName: f['original_name'] as String,
        relativePath: f['relative_path'] as String?,
        sizeBytes: f['size_bytes'] as int,
        strategy: f['strategy'] as String,
        uploadStatus: f['upload_status'] as String,
        uploadId: f['upload_id'] as String?,
        partSizeBytes: f['part_size_bytes'] as int?,
        completedParts: completed,
        remainingParts: remaining,
        singleUploadUrl: f['single_upload_url'] as String?,
      );
    }).toList();
  }

  Future<List<TransferSession>> fetchTransferHistory({
    String? userToken,
    String? deviceId,
    String? deviceToken,
  }) async {
    final resp = await _client.get(
      _uri('/api/v1/transfers/history'),
      headers: {
        if (userToken != null && userToken.isNotEmpty)
          'Authorization': 'Bearer $userToken',
        if (deviceId != null && deviceId.isNotEmpty) 'X-Device-ID': deviceId,
        if (deviceToken != null && deviceToken.isNotEmpty)
          'X-Device-Token': deviceToken,
      },
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['transfers'] as List<dynamic>? ?? const [];
    return list.map((raw) {
      final item = raw as Map<String, dynamic>;
      final count = item['file_count'] as int? ?? 0;
      final totalBytes = item['total_bytes'] as int? ?? 0;
      return TransferSession(
        id: item['transfer_id'] as String,
        direction: item['direction'] == 'received'
            ? TransferDirection.receive
            : TransferDirection.send,
        mode: item['mode'] == 'hybrid' ? TransferMode.hybrid : TransferMode.cloud,
        peerName: item['sender_label'] as String? ?? 'Device',
        senderEmail: item['sender_email'] as String?,
        recipientEmail: item['recipient_email'] as String?,
        files: [
          if (count > 0)
            TransferFileItem(
              id: '${item['transfer_id']}_summary',
              name: '$count file(s)',
              sizeBytes: totalBytes,
            ),
        ],
        fileCount: count,
        status: _parseStatus(item['status'] as String? ?? 'ready'),
        createdAt: DateTime.parse(item['created_at'] as String),
        expiresAt: DateTime.parse(item['expires_at'] as String),
        downloadCount: item['download_count'] as int? ?? 0,
        maxDownloads: item['max_downloads'] as int? ?? 5,
      );
    }).toList();
  }

  Future<TransferSession> completeTransfer({
    required String transferId,
    required String senderToken,
    required List<
            ({
              String fileId,
              String? sha256,
              List<({int partNumber, String etag})> parts,
            })>
        files,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/complete'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $senderToken',
      },
      body: jsonEncode({
        'files': [
          for (final f in files)
            {
              'file_id': f.fileId,
              if (f.sha256 != null) 'sha256': f.sha256,
              if (f.parts.isNotEmpty)
                'parts': [
                  for (final p in f.parts)
                    {'part_number': p.partNumber, 'etag': p.etag},
                ],
            },
        ],
      }),
    );
    final data = _decodeJsonOrThrow(resp);
    return _sessionFromDetailsJson(
      data,
      direction: TransferDirection.send,
      senderToken: senderToken,
    );
  }

  Future<TransferSession> inspectTransfer({
    required String transferId,
    required String token,
    String? password,
  }) async {
    final resp = await _client.get(
      _uri('/api/v1/transfers/$transferId'),
      headers: {
        'Authorization': 'Bearer $token',
        if (password != null && password.isNotEmpty)
          'X-Transfer-Password': password,
      },
    );
    final data = _decodeJsonOrThrow(resp);
    final role = data['role'] as String?;
    return _sessionFromDetailsJson(
      data,
      direction:
          role == 'sender' ? TransferDirection.send : TransferDirection.receive,
      recipientToken: role == 'recipient' ? token : null,
      senderToken: role == 'sender' ? token : null,
    );
  }

  Future<void> acceptTransfer({
    required String transferId,
    required String recipientToken,
    String? password,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/accept'),
      headers: {
        'Authorization': 'Bearer $recipientToken',
        if (password != null && password.isNotEmpty)
          'X-Transfer-Password': password,
      },
    );
    _decodeJsonOrThrow(resp);
  }

  Future<void> rejectTransfer({
    required String transferId,
    required String recipientToken,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/reject'),
      headers: {'Authorization': 'Bearer $recipientToken'},
    );
    _decodeJsonOrThrow(resp);
  }

  Future<List<DownloadFileInstruction>> authorizeDownloads({
    required String transferId,
    required String recipientToken,
    String? password,
  }) async {
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/download-authorizations'),
      headers: {
        'Authorization': 'Bearer $recipientToken',
        if (password != null && password.isNotEmpty)
          'X-Transfer-Password': password,
      },
    );
    final data = _decodeJsonOrThrow(resp);
    final list = data['files'] as List<dynamic>;
    return list.map((raw) {
      final item = raw as Map<String, dynamic>;
      return DownloadFileInstruction(
        fileId: item['file_id'] as String,
        originalName: sanitizeFileName(item['original_name'] as String),
        relativePath: sanitizeRelativePath(item['relative_path'] as String?),
        sizeBytes: item['size_bytes'] as int,
        mimeType: item['mime_type'] as String,
        sha256: item['sha256'] as String?,
        isRisky: item['is_risky'] as bool? ?? false,
        downloadUrl: item['download_url'] as String,
      );
    }).toList();
  }

  /// Streams a presigned download directly to a temporary `.part` file with Range resume,
  /// verifies SHA-256 across the full file, and atomically moves to [destinationPath].
  Future<String> downloadAndVerifyFile({
    required String downloadUrl,
    required String destinationPath,
    required String? expectedSha256,
    required void Function(int bytesReceived) onProgress,
    TransferCancelToken? cancelToken,
  }) async {
    final tempFile = File('$destinationPath.part');
    await tempFile.parent.create(recursive: true);

    final existingBytes = await tempFile.exists() ? await tempFile.length() : 0;
    final request = http.Request('GET', Uri.parse(downloadUrl));
    if (existingBytes > 0) {
      request.headers['Range'] = 'bytes=$existingBytes-';
    }
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CloudApiException(
        statusCode: response.statusCode,
        code: 'storage_download_failed',
        message: 'Download failed (${response.statusCode}).',
      );
    }

    final isPartial = response.statusCode == 206 && existingBytes > 0;
    var received = isPartial ? existingBytes : 0;
    if (isPartial) {
      onProgress(received);
    }

    final sink = tempFile.openWrite(
      mode: isPartial ? FileMode.append : FileMode.write,
    );

    try {
      await for (final chunk in response.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw StateError('Download cancelled by user.');
        }
        if (cancelToken?.isPaused ?? false) {
          throw TransferPausedException();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received);
      }
      await sink.flush();
      await sink.close();
    } on TransferPausedException {
      await sink.close();
      rethrow;
    } catch (e) {
      await sink.close();
      if (cancelToken?.isCancelled ?? false) {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
      rethrow;
    }

    final actualSha = await computeFileSha256(tempFile.path);
    if (expectedSha256 != null &&
        actualSha.toLowerCase() != expectedSha256.toLowerCase()) {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      throw CloudApiException(
        statusCode: 422,
        code: 'sha256_mismatch',
        message:
            'Downloaded file failed SHA-256 integrity verification and was discarded.',
      );
    }

    final targetFile = File(destinationPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(destinationPath);
    return actualSha;
  }

  Future<void> revokeTransfer({
    required String transferId,
    required String senderToken,
  }) async {
    final resp = await _client.delete(
      _uri('/api/v1/transfers/$transferId'),
      headers: {'Authorization': 'Bearer $senderToken'},
    );
    _decodeJsonOrThrow(resp);
  }

  Future<void> reportProgress({
    required String transferId,
    required String token,
    required String phase,
    required int bytesTransferred,
    required int totalBytes,
    String? fileId,
  }) async {
    if (totalBytes <= 0) return;
    final resp = await _client.post(
      _uri('/api/v1/transfers/$transferId/progress'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'phase': phase,
        'bytes_transferred': bytesTransferred,
        'total_bytes': totalBytes,
        'file_id': ?fileId,
      }),
    );
    _decodeJsonOrThrow(resp);
  }

  TransferSession _sessionFromDetailsJson(
    Map<String, dynamic> data, {
    required TransferDirection direction,
    String? senderToken,
    String? recipientToken,
  }) {
    final filesList = (data['files'] as List<dynamic>? ?? const []).map((raw) {
      final f = raw as Map<String, dynamic>;
      return TransferFileItem(
        id: f['file_id'] as String,
        name: sanitizeFileName(f['original_name'] as String),
        relativePath: sanitizeRelativePath(f['relative_path'] as String?),
        sizeBytes: f['size_bytes'] as int,
        mimeType: f['mime_type'] as String? ?? 'application/octet-stream',
        sha256: f['sha256'] as String?,
        isRisky: f['is_risky'] as bool? ?? false,
      );
    }).toList();

    return TransferSession(
      id: data['transfer_id'] as String,
      direction: direction,
      mode: data['mode'] == 'hybrid' ? TransferMode.hybrid : TransferMode.cloud,
      peerName: data['sender_label'] as String? ?? 'Sender',
      files: filesList,
      status: _parseStatus(data['status'] as String? ?? 'created'),
      createdAt: DateTime.parse(data['created_at'] as String),
      expiresAt: DateTime.parse(data['expires_at'] as String),
      maxDownloads: data['max_downloads'] as int? ?? 5,
      downloadCount: data['download_count'] as int? ?? 0,
      fileCount: data['file_count'] as int? ?? filesList.length,
      requiresPassword: data['requires_password'] as bool? ?? false,
      passwordVerified: data['password_verified'] as bool? ?? true,
      shortCode: data['short_code'] as String?,
      senderToken: senderToken,
      recipientToken: recipientToken,
      shareUrl: recipientToken != null
          ? '$_baseUrl/t/${data['transfer_id']}?token=$recipientToken'
          : null,
      senderEmail: data['sender_email'] as String?,
      recipientEmail: data['recipient_email'] as String?,
    );
  }

  TransferStatus _parseStatus(String raw) {
    switch (raw) {
      case 'ready':
      case 'accepted':
        return TransferStatus.awaitingAcceptance;
      case 'completed':
        return TransferStatus.completed;
      case 'uploading':
      case 'downloading':
      case 'transferring':
        return TransferStatus.transferring;
      case 'paused':
        return TransferStatus.paused;
      case 'rejected':
        return TransferStatus.rejected;
      case 'revoked':
        return TransferStatus.cancelled;
      case 'expired':
        return TransferStatus.expired;
      default:
        return TransferStatus.draft;
    }
  }
}
