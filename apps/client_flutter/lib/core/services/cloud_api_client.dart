import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/transfer_models.dart';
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

class TransferCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() {
    _cancelled = true;
  }
}

class RegisteredUploadInstruction {
  RegisteredUploadInstruction({
    required this.fileId,
    required this.originalName,
    required this.sizeBytes,
    required this.strategy,
    this.uploadUrl,
    this.uploadId,
    this.partSizeBytes,
    this.parts = const [],
  });

  final String fileId;
  final String originalName;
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
  });

  final String fileId;
  final String originalName;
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

  Future<TransferSession> createTransfer({
    required String senderLabel,
    TransferMode mode = TransferMode.cloud,
    int ttlHours = 24,
    int maxDownloads = 5,
    bool enableShortCode = true,
    String? password,
    String? senderEmail,
    String? recipientEmail,
  }) async {
    final trimmedPassword = password?.trim();
    final normalizedSenderEmail = senderEmail?.trim().toLowerCase();
    final normalizedRecipientEmail = recipientEmail?.trim().toLowerCase();
    final resp = await _client.post(
      _uri('/api/v1/transfers'),
      headers: const {'Content-Type': 'application/json'},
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

  Future<List<EmailInboxTransfer>> fetchEmailInbox(String email) async {
    final encoded = Uri.encodeQueryComponent(email.trim().toLowerCase());
    final resp = await _client.get(
      _uri('/api/v1/transfers/inbox?email=$encoded'),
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
    var totalSent = 0;

    for (final part in instruction.parts) {
      if (cancelToken?.isCancelled ?? false) {
        throw StateError('Upload cancelled by user.');
      }
      final start = (part.partNumber - 1) * partSize;
      final end = (start + partSize).clamp(0, instruction.sizeBytes);
      final partLength = end - start;

      String? etag;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (cancelToken?.isCancelled ?? false) {
          throw StateError('Upload cancelled by user.');
        }
        final req = http.StreamedRequest('PUT', Uri.parse(part.uploadUrl));
        req.contentLength = partLength;
        var partSent = 0;
        final sub = file.openRead(start, end).listen(
          (chunk) {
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
    }
    return completedParts;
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
        sizeBytes: item['size_bytes'] as int,
        mimeType: item['mime_type'] as String,
        sha256: item['sha256'] as String?,
        isRisky: item['is_risky'] as bool? ?? false,
        downloadUrl: item['download_url'] as String,
      );
    }).toList();
  }

  /// Streams a presigned download directly to a temporary `.part` file, verifies SHA-256,
  /// and atomically renames to [destinationPath] only if integrity passes.
  Future<String> downloadAndVerifyFile({
    required String downloadUrl,
    required String destinationPath,
    required String? expectedSha256,
    required void Function(int bytesReceived) onProgress,
    TransferCancelToken? cancelToken,
  }) async {
    final tempFile = File('$destinationPath.part');
    await tempFile.parent.create(recursive: true);

    final request = http.Request('GET', Uri.parse(downloadUrl));
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CloudApiException(
        statusCode: response.statusCode,
        code: 'storage_download_failed',
        message: 'Download failed (${response.statusCode}).',
      );
    }

    final sink = tempFile.openWrite();
    final digestOutput = _HashSink();
    final hashInput = sha256.startChunkedConversion(digestOutput);
    var received = 0;

    try {
      await for (final chunk in response.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw StateError('Download cancelled by user.');
        }
        sink.add(chunk);
        hashInput.add(chunk);
        received += chunk.length;
        onProgress(received);
      }
      await sink.flush();
      await sink.close();
      hashInput.close();
    } catch (e) {
      await sink.close();
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      rethrow;
    }

    final actualSha = digestOutput.digest?.toString();
    if (expectedSha256 != null &&
        actualSha != null &&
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
    return actualSha ?? '';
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
      case 'uploading':
        return TransferStatus.transferring;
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

class _HashSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}
