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

  final String localDeviceId;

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

  Future<void> sendFilesToPeer({
    required DiscoveredPeer peer,
    required String senderName,
    required List<TransferFileItem> files,
    required void Function(TransferStatus status) onStatusChanged,
    required void Function(int fileIndex, int bytesSent) onFileProgress,
    TransferCancelToken? cancelToken,
    Duration decisionPollInterval = const Duration(milliseconds: 350),
    Duration approvalTimeout = const Duration(minutes: 2),
  }) async {
    final verified = await _verifyWithFallback(peer);
    final targetAddress = verified.resolvedAddress;

    // 1. Stream-compute SHA-256 hashes locally before sending
    final hashedFiles = <TransferFileItem>[];
    for (final file in files) {
      if (file.localPath == null) {
        throw LanTransferException('missing_path', 'File ${file.name} has no local path.');
      }
      final sha = file.sha256 ?? await computeFileSha256(file.localPath!);
      hashedFiles.add(file.copyWith(sha256: sha));
    }

    final client = _createPinnedClient(peer);
    try {
      // 2. Prepare session on peer
      final sessionId = 'lan_${DateTime.now().microsecondsSinceEpoch}';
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

      // 3. Poll for explicit recipient Accept / Reject
      final deadline = DateTime.now().add(approvalTimeout);
      String? lanToken;
      while (DateTime.now().isBefore(deadline)) {
        if (cancelToken?.isCancelled ?? false) {
          throw LanTransferException('cancelled', 'Transfer cancelled by sender.');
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

      onStatusChanged(TransferStatus.transferring);

      // 4. Stream each file directly over encrypted LAN HTTPS
      for (var i = 0; i < hashedFiles.length; i++) {
        final f = hashedFiles[i];
        final uploadReq = await client.postUrl(
          _lanUri(
            targetAddress,
            peer.port,
            '/lan/v1/sessions/$sessionId/upload',
            queryParameters: {'file_id': f.id},
          ),
        );
        uploadReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $lanToken');
        uploadReq.contentLength = f.sizeBytes;

        var sent = 0;
        await for (final chunk in File(f.localPath!).openRead()) {
          if (cancelToken?.isCancelled ?? false) {
            throw LanTransferException('cancelled', 'Transfer cancelled by sender.');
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
