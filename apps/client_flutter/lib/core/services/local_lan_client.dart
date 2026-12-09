import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/transfer_models.dart';
import '../utils/file_hasher.dart';
import 'cloud_api_client.dart';
import 'lan_tls_identity.dart';

class LanTransferException implements Exception {
  LanTransferException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'LanTransferException($code): $message';
}

/// Direct LAN HTTPS client with peer certificate SHA-256 fingerprint pinning.
class LocalLanClient {
  LocalLanClient({required this.localDeviceId});

  String localDeviceId;

  void updateLocalDeviceId(String id) {
    final cleaned = id.trim();
    if (cleaned.isNotEmpty) {
      localDeviceId = cleaned;
    }
  }

  HttpClient _createPinnedClient(DiscoveredPeer peer) {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    client.badCertificateCallback = (X509Certificate cert, String host, int port) {
      if (peer.fingerprint == null || peer.fingerprint!.isEmpty) {
        // Without an advertised fingerprint, reject untrusted LAN certs unless verified
        return false;
      }
      final actual = LanTlsIdentity.fingerprintFromDer(cert.der);
      return actual.toLowerCase() == peer.fingerprint!.toLowerCase();
    };
    return client;
  }

  Uri _lanUri(
    String host,
    int port,
    String path, {
    Map<String, String>? queryParameters,
  }) {
    final cleanHost = host.split('%').first.trim();
    return Uri(
      scheme: 'https',
      host: cleanHost,
      port: port,
      path: path,
      queryParameters: queryParameters,
    );
  }

  Future<Map<String, dynamic>> verifyPeerEndpoint(DiscoveredPeer peer) async {
    final result = await _verifyWithFallback(peer);
    return result.info;
  }

  Future<({String resolvedAddress, Map<String, dynamic> info})>
      _verifyWithFallback(DiscoveredPeer peer) async {
    final candidates = <String>[peer.address, ...peer.fallbackAddresses];
    SocketException? lastSocketError;

    for (final addr in candidates) {
      final client = _createPinnedClient(peer);
      try {
        final req = await client.getUrl(_lanUri(addr, peer.port, '/lan/v1/info'));
        final resp = await req.close();
        final body = jsonDecode(await utf8.decoder.bind(resp).join())
            as Map<String, dynamic>;
        if (resp.statusCode != 200) {
          throw LanTransferException(
            'peer_unreachable',
            'Peer returned status ${resp.statusCode}.',
          );
        }
        if (body['device_id'] != null && body['device_id'] != peer.id) {
          throw LanTransferException(
            'peer_identity_mismatch',
            'Advertised peer ID did not match endpoint response.',
          );
        }
        return (resolvedAddress: addr, info: body);
      } on HandshakeException catch (e) {
        throw LanTransferException(
          'tls_pinning_failed',
          'Peer TLS certificate did not match advertised fingerprint: $e',
        );
      } on SocketException catch (e) {
        lastSocketError = e;
      } finally {
        client.close(force: true);
      }
    }

    throw LanTransferException(
      'lan_unreachable',
      'Could not reach ${peer.displayName} over LAN (${lastSocketError?.message ?? 'connection failed'}).',
    );
  }

  Future<({String sessionId, String lanToken, String resolvedAddress})>
      _prepareOrReuseSession({
    required DiscoveredPeer peer,
    required String senderName,
    required List<TransferFileItem> hashedFiles,
    required void Function(TransferStatus status) onStatusChanged,
    TransferCancelToken? cancelToken,
    Duration decisionPollInterval = const Duration(milliseconds: 350),
    Duration approvalTimeout = const Duration(minutes: 2),
    String? existingSessionId,
    String? existingLanToken,
  }) async {
    final verified = await _verifyWithFallback(peer);
    final targetAddress = verified.resolvedAddress;
    if (existingSessionId != null && existingLanToken != null) {
      return (
        sessionId: existingSessionId,
        lanToken: existingLanToken,
        resolvedAddress: targetAddress,
      );
    }

    final client = _createPinnedClient(peer);
    try {
      final sessionId =
          existingSessionId ?? 'lan_${DateTime.now().microsecondsSinceEpoch}';
      final prepReq = await client.postUrl(
        _lanUri(targetAddress, peer.port, '/lan/v1/prepare'),
      );
      prepReq.headers.contentType = ContentType.json;
      prepReq.write(jsonEncode({
        'session_id': sessionId,
        'sender_id': localDeviceId,
        'sender_name': senderName,
        'files': [
          for (final f in hashedFiles)
            {
              'id': f.id,
              'name': f.name,
              if (f.relativePath != null) 'relative_path': f.relativePath,
              'size_bytes': f.sizeBytes,
              'mime_type': f.mimeType,
              'sha256': f.sha256,
            },
        ],
      }));
      final prepResp = await prepReq.close();
      await prepResp.drain<void>();
      if (prepResp.statusCode != HttpStatus.accepted) {
        throw LanTransferException(
          'prepare_failed',
          'Peer refused transfer preparation (${prepResp.statusCode}).',
        );
      }

      onStatusChanged(TransferStatus.awaitingAcceptance);

      final deadline = DateTime.now().add(approvalTimeout);
      String? lanToken;
      while (DateTime.now().isBefore(deadline)) {
        if (cancelToken?.isCancelled ?? false) {
          throw LanTransferException('cancelled', 'Transfer cancelled by sender.');
        }
        if (cancelToken?.isPaused ?? false) {
          throw LanTransferException('paused', 'Transfer paused by sender.');
        }
        final decReq = await client.getUrl(
          _lanUri(
            targetAddress,
            peer.port,
            '/lan/v1/sessions/$sessionId/decision',
          ),
        );
        final decResp = await decReq.close();
        final decBody = jsonDecode(await utf8.decoder.bind(decResp).join())
            as Map<String, dynamic>;
        final status = decBody['status'] as String?;
        if (status == 'accepted') {
          lanToken = decBody['token'] as String?;
          break;
        }
        if (status == 'rejected') {
          onStatusChanged(TransferStatus.rejected);
          throw LanTransferException(
            'rejected',
            '${peer.displayName} declined the incoming transfer.',
          );
        }
        await Future<void>.delayed(decisionPollInterval);
      }

      if (lanToken == null) {
        throw LanTransferException(
          'approval_timeout',
          'Timed out waiting for ${peer.displayName} to accept.',
        );
      }
      return (
        sessionId: sessionId,
        lanToken: lanToken,
        resolvedAddress: targetAddress,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<({int bytesReceived, bool completed})> _fetchRemoteFileOffset({
    required HttpClient client,
    required String host,
    required int port,
    required String sessionId,
    required String lanToken,
    required String fileId,
  }) async {
    try {
      final req = await client.getUrl(
        _lanUri(
          host,
          port,
          '/lan/v1/sessions/$sessionId/status',
          queryParameters: {'file_id': fileId},
        ),
      );
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $lanToken');
      final resp = await req.close();
      final body = jsonDecode(await utf8.decoder.bind(resp).join())
          as Map<String, dynamic>;
      if (resp.statusCode == HttpStatus.ok) {
        return (
          bytesReceived: (body['bytes_received'] as num?)?.toInt() ?? 0,
          completed: body['completed'] as bool? ?? false,
        );
      }
    } catch (_) {}
    return (bytesReceived: 0, completed: false);
  }

  Future<void> sendFilesToPeer({
    required DiscoveredPeer peer,
    required String senderName,
    required List<TransferFileItem> files,
    required void Function(TransferStatus status) onStatusChanged,
    required void Function(int fileIndex, int bytesSent) onFileProgress,
    TransferCancelToken? cancelToken,
    Duration decisionPollInterval = const Duration(milliseconds: 350),
    Duration approvalTimeout = const Duration(minutes: 2),
    String? resumeSessionId,
    String? resumeLanToken,
    void Function(String sessionId, String lanToken)? onSessionAuthorized,
  }) async {
    // 1. Stream-compute SHA-256 hashes locally before sending
    final hashedFiles = <TransferFileItem>[];
    for (final file in files) {
      if (file.localPath == null) {
        throw LanTransferException('missing_path', 'File ${file.name} has no local path.');
      }
      final sha = file.sha256 ?? await computeFileSha256(file.localPath!);
      hashedFiles.add(file.copyWith(sha256: sha));
    }

    final prepared = await _prepareOrReuseSession(
      peer: peer,
      senderName: senderName,
      hashedFiles: hashedFiles,
      onStatusChanged: onStatusChanged,
      cancelToken: cancelToken,
      decisionPollInterval: decisionPollInterval,
      approvalTimeout: approvalTimeout,
      existingSessionId: resumeSessionId,
      existingLanToken: resumeLanToken,
    );
    onSessionAuthorized?.call(prepared.sessionId, prepared.lanToken);
    onStatusChanged(TransferStatus.transferring);

    final client = _createPinnedClient(peer);
    try {
      // Stream each file directly over encrypted LAN HTTPS with offset resume
      for (var i = 0; i < hashedFiles.length; i++) {
        final f = hashedFiles[i];
        final remote = await _fetchRemoteFileOffset(
          client: client,
          host: prepared.resolvedAddress,
          port: peer.port,
          sessionId: prepared.sessionId,
          lanToken: prepared.lanToken,
          fileId: f.id,
        );
        if (remote.completed) {
          onFileProgress(i, f.sizeBytes);
          continue;
        }
        final offset = remote.bytesReceived.clamp(0, f.sizeBytes);
        onFileProgress(i, offset);

        final uploadReq = await client.postUrl(
          _lanUri(
            prepared.resolvedAddress,
            peer.port,
            '/lan/v1/sessions/${prepared.sessionId}/upload',
            queryParameters: {'file_id': f.id},
          ),
        );
        uploadReq.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${prepared.lanToken}',
        );
        if (offset > 0) {
          uploadReq.headers.set('x-file-offset', '$offset');
        }
        uploadReq.contentLength = f.sizeBytes - offset;

        var sent = offset;
        await for (final chunk in File(f.localPath!).openRead(offset)) {
          if (cancelToken?.isCancelled ?? false) {
            uploadReq.abort();
            unawaited(uploadReq.done.then<void>((_) {}, onError: (_) {}));
            throw LanTransferException('cancelled', 'Transfer cancelled by sender.');
          }
          if (cancelToken?.isPaused ?? false) {
            uploadReq.abort();
            unawaited(uploadReq.done.then<void>((_) {}, onError: (_) {}));
            throw LanTransferException('paused', 'Transfer paused by sender.');
          }
          uploadReq.add(chunk);
          sent += chunk.length;
          onFileProgress(i, sent);
        }

        final uploadResp = await uploadReq.close();
        final bodyStr = await utf8.decoder.bind(uploadResp).join();
        if (uploadResp.statusCode != HttpStatus.ok) {
          throw LanTransferException(
            'upload_failed',
            'Peer failed to verify ${f.name}: $bodyStr',
          );
        }
        onFileProgress(i, f.sizeBytes);
      }

      onStatusChanged(TransferStatus.completed);
    } finally {
      client.close(force: true);
    }
  }
}
