import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/cloud_api_client.dart';
import 'package:client_flutter/core/services/lan_tls_identity.dart';
import 'package:client_flutter/core/services/local_discovery_service.dart';
import 'package:client_flutter/core/services/local_lan_client.dart';
import 'package:client_flutter/core/services/local_lan_server.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:client_flutter/core/utils/formatters.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _StubDiscoveryBackend implements LocalDiscoveryBackend {
  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Stream<LocalDiscoverySignal> get signals => const Stream.empty();

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {}

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test('sanitizeRelativePath allows safe nested paths and blocks traversal', () {
    expect(sanitizeRelativePath('Photos/2026/beach.jpg'), 'Photos/2026/beach.jpg');
    expect(sanitizeRelativePath(r'Work\Q4\report.pdf'), 'Work/Q4/report.pdf');
    expect(sanitizeRelativePath('../etc/passwd'), isNull);
    expect(sanitizeRelativePath('Photos/../../secret.txt'), isNull);
    expect(sanitizeRelativePath('/abs/path/file.txt'), isNull);
    expect(sanitizeRelativePath(r'C:\Windows\System32\cmd.exe'), isNull);
    expect(sanitizeRelativePath('   '), isNull);
  });

  test('AppState.stageFolder preserves relative paths and skips metadata junk', () async {
    final tempDir = await Directory.systemTemp.createTemp('fshare_folder_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final subDir = Directory('${tempDir.path}/Project/Sub');
    await subDir.create(recursive: true);
    await File('${tempDir.path}/Project/readme.txt').writeAsString('hello');
    await File('${subDir.path}/data.bin').writeAsBytes([1, 2, 3, 4]);
    await File('${tempDir.path}/Project/.DS_Store').writeAsString('junk');
    await File('${tempDir.path}/Project/empty.txt').writeAsString('');

    final appState = AppState();
    addTearDown(appState.dispose);

    final result = await appState.stageFolder('${tempDir.path}/Project');
    expect(result.addedCount, 2);
    expect(result.skippedEmpty, 1);

    final relPaths = appState.stagedSendFiles.map((f) => f.relativePath).toSet();
    expect(relPaths, {'Project/readme.txt', 'Project/Sub/data.bin'});
  });

  test('Cloud OTP auth + Pairing + Pause/Resume skips completed parts', () async {
    final tempDir = await Directory.systemTemp.createTemp('fshare_cloud_resume_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final payload = Uint8List.fromList(List.generate(64, (i) => i));
    final filePath = '${tempDir.path}/sample.bin';
    await File(filePath).writeAsBytes(payload);

    final uploadedPartUrls = <String>[];
    final recordedParts = <int>[];
    var completeCalled = false;

    final mockHttp = MockClient((request) async {
      final path = request.url.path;

      if (request.method == 'POST' && path == '/api/v1/auth/otp/request') {
        return http.Response(
          jsonEncode({
            'email': 'manish@gmail.com',
            'expires_in_seconds': 600,
            'delivery': 'console_dev',
            'dev_otp': '654321',
          }),
          200,
        );
      }

      if (request.method == 'POST' && path == '/api/v1/auth/otp/verify') {
        return http.Response(
          jsonEncode({
            'access_token': 'sess1.testtoken',
            'expires_at': '2027-01-01T00:00:00Z',
            'user': {
              'user_id': 'u1',
              'email': 'manish@gmail.com',
              'display_name': 'Manish',
            },
          }),
          200,
        );
      }

      if (request.method == 'GET' && path == '/api/v1/transfers/inbox') {
        expect(request.headers['authorization'], 'Bearer sess1.testtoken');
        return http.Response(jsonEncode({'email': 'manish@gmail.com', 'transfers': []}), 200);
      }

      if (request.method == 'GET' && path == '/api/v1/transfers/history') {
        return http.Response(jsonEncode({'transfers': []}), 200);
      }

      if (request.method == 'POST' && path == '/api/v1/devices') {
        return http.Response(
          jsonEncode({'device_id': 'dev_111', 'device_token': 'devtok_111'}),
          201,
        );
      }

      if (request.method == 'GET' && path == '/api/v1/pairings') {
        return http.Response(jsonEncode({'pairings': []}), 200);
      }

      if (request.method == 'POST' && path == '/api/v1/pairings/request') {
        return http.Response(
          jsonEncode({
            'pairing_id': 'pair_1',
            'pairing_code': '778899',
            'expires_at': '2027-01-01T00:05:00Z',
          }),
          200,
        );
      }

      if (request.method == 'POST' && path == '/api/v1/transfers') {
        return http.Response(
          jsonEncode({
            'transfer_id': 't_resume_1',
            'sender_label': 'MacBook',
            'mode': 'cloud',
            'status': 'created',
            'max_downloads': 5,
            'expires_at': '2027-01-02T00:00:00Z',
            'created_at': '2026-12-01T00:00:00Z',
            'sender_token': 'sendtok_1',
            'recipient_token': 'rectok_1',
            'share_url': 'http://localhost:8000/t/t_resume_1?token=rectok_1',
            'short_code': 'RSM123',
            'requires_password': false,
          }),
          201,
        );
      }

      if (request.method == 'POST' && path == '/api/v1/transfers/t_resume_1/files') {
        return http.Response(
          jsonEncode({
            'files': [
              {
                'file_id': 'f_1',
                'original_name': 'sample.bin',
                'size_bytes': 64,
                'strategy': 'multipart',
                'upload_id': 'u_multi_1',
                'part_size_bytes': 32,
                'parts': [
                  {'part_number': 1, 'upload_url': 'https://s3.local/part1'},
                  {'part_number': 2, 'upload_url': 'https://s3.local/part2'},
                ],
              }
            ],
          }),
          200,
        );
      }

      if (request.method == 'PUT' && request.url.host == 's3.local') {
        uploadedPartUrls.add(request.url.path);
        return http.Response('', 200, headers: {'etag': '"etag-${request.url.path}"'});
      }

      if (request.method == 'POST' && path == '/api/v1/transfers/t_resume_1/files/f_1/parts') {
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        recordedParts.add(decoded['part_number'] as int);
        return http.Response(jsonEncode({'ok': true}), 200);
      }

      if (request.method == 'GET' && path == '/api/v1/transfers/t_resume_1/resume-state') {
        return http.Response(
          jsonEncode({
            'transfer_id': 't_resume_1',
            'files': [
              {
                'file_id': 'f_1',
                'original_name': 'sample.bin',
                'size_bytes': 64,
                'strategy': 'multipart',
                'upload_status': 'uploading',
                'upload_id': 'u_multi_1',
                'part_size_bytes': 32,
                'completed_parts': [
                  {'part_number': 1, 'etag': '"etag-/part1"'},
                ],
                'remaining_parts': [
                  {'part_number': 2, 'upload_url': 'https://s3.local/part2'},
                ],
              }
            ],
          }),
          200,
        );
      }

      if (request.method == 'POST' && path == '/api/v1/transfers/t_resume_1/complete') {
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        final files = decoded['files'] as List<dynamic>;
        final firstFile = files.first as Map<String, dynamic>;
        final parts = firstFile['parts'] as List<dynamic>;
        expect(parts.length, 2);
        completeCalled = true;
        return http.Response(
          jsonEncode({
            'transfer_id': 't_resume_1',
            'sender_label': 'MacBook',
            'mode': 'cloud',
            'status': 'ready',
            'max_downloads': 5,
            'expires_at': '2027-01-02T00:00:00Z',
            'created_at': '2026-12-01T00:00:00Z',
          }),
          200,
        );
      }

      return http.Response('{}', 200);
    });

    final api = CloudApiClient(baseUrl: 'http://localhost:8000', httpClient: mockHttp);
    final appState = AppState(
      cloudClient: api,
      localDiscovery: LocalDiscoveryService(
        localDeviceId: 'dev_test',
        backend: _StubDiscoveryBackend(),
      ),
    );
    addTearDown(appState.dispose);

    // 1. OTP sign-in
    final otpRequested = await appState.requestEmailOtp(email: 'manish@gmail.com');
    expect(otpRequested, isTrue);
    expect(appState.lastDevOtpHint, '654321');
    final verified = await appState.verifyEmailOtp(email: 'manish@gmail.com', otp: '654321');
    expect(verified, isTrue);
    expect(appState.isEmailAuthenticated, isTrue);

    // 2. Device pairing code generation
    final pairing = await appState.requestDevicePairing();
    expect(pairing?.pairingCode, '778899');

    // 3. Pause after part 1 then Resume skipping part 1
    appState.stageFile(name: 'sample.bin', sizeBytes: payload.length, localPath: filePath);
    final cancelToken = TransferCancelToken();
    final partsAfterPause = <({int partNumber, String etag})>[];
    try {
      await api.uploadFileDirect(
        instruction: RegisteredUploadInstruction(
          fileId: 'f_1',
          originalName: 'sample.bin',
          sizeBytes: 64,
          strategy: 'multipart',
          uploadId: 'u_multi_1',
          partSizeBytes: 32,
          parts: [
            (partNumber: 1, uploadUrl: 'https://s3.local/part1'),
            (partNumber: 2, uploadUrl: 'https://s3.local/part2'),
          ],
        ),
        filePath: filePath,
        contentType: 'application/octet-stream',
        cancelToken: cancelToken,
        onPartUploaded: (partNumber, etag, sizeBytes) {
          partsAfterPause.add((partNumber: partNumber, etag: etag));
          cancelToken.pause();
        },
        onProgress: (_) {},
      );
      fail('Expected TransferPausedException');
    } on TransferPausedException {
      expect(partsAfterPause.length, 1);
      expect(uploadedPartUrls, ['/part1']);
    }

    uploadedPartUrls.clear();
    final resumeStates = await api.fetchResumeState(
      transferId: 't_resume_1',
      senderToken: 'sendtok_1',
    );
    final st = resumeStates.first;
    final remParts = await api.uploadFileDirect(
      instruction: RegisteredUploadInstruction(
        fileId: st.fileId,
        originalName: st.originalName,
        sizeBytes: st.sizeBytes,
        strategy: st.strategy,
        uploadId: st.uploadId,
        partSizeBytes: st.partSizeBytes,
        parts: st.remainingParts,
      ),
      filePath: filePath,
      contentType: 'application/octet-stream',
      skipPartNumbers: st.completedParts.map((p) => p.partNumber).toSet(),
      onProgress: (_) {},
    );
    expect(uploadedPartUrls, ['/part2']);
    await api.completeTransfer(
      transferId: 't_resume_1',
      senderToken: 'sendtok_1',
      files: [
        (
          fileId: 'f_1',
          sha256: sha256.convert(payload).toString(),
          parts: [...st.completedParts, ...remParts],
        ),
      ],
    );
    expect(completeCalled, isTrue);
  });

  test('LocalLanServer + LocalLanClient supports offset resume after pause and relative paths', () async {
    final sendDir = await Directory.systemTemp.createTemp('fshare_lan_send_');
    final recvDir = await Directory.systemTemp.createTemp('fshare_lan_recv_');
    addTearDown(() async {
      if (await sendDir.exists()) await sendDir.delete(recursive: true);
      if (await recvDir.exists()) await recvDir.delete(recursive: true);
    });

    final fileBytes = Uint8List.fromList(List.generate(256 * 1024, (i) => i % 251));
    final filePath = '${sendDir.path}/big.bin';
    await File(filePath).writeAsBytes(fileBytes);
    final expectedSha = sha256.convert(fileBytes).toString();

    final serverId = LanTlsIdentity.generate(commonName: 'ReceiverMac');
    final server = LocalLanServer(
      deviceId: 'recv_dev_1',
      deviceName: 'ReceiverMac',
      platformName: 'macos',
      tlsIdentity: serverId,
      saveDirectoryProvider: () async => recvDir.path,
    );
    final port = await server.start(bindAddress: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(server.dispose);

    server.watchSessions.listen((sessions) {
      for (final s in sessions) {
        if (s.status == TransferStatus.awaitingAcceptance) {
          server.acceptSession(s.sessionId);
        }
      }
    });

    final client = LocalLanClient(localDeviceId: 'send_dev_1');
    final peer = DiscoveredPeer(
      id: 'recv_dev_1',
      displayName: 'ReceiverMac',
      platform: 'macos',
      address: '127.0.0.1',
      port: port,
      fingerprint: serverId.fingerprintSha256,
      lastSeen: DateTime.now(),
    );

    final items = [
      TransferFileItem(
        id: 'lan_f_1',
        name: 'big.bin',
        relativePath: 'Docs/big.bin',
        sizeBytes: fileBytes.length,
        sha256: expectedSha,
        localPath: filePath,
      ),
    ];

    String? savedSessionId;
    String? savedLanToken;
    final pauseToken = TransferCancelToken();

    try {
      await client.sendFilesToPeer(
        peer: peer,
        senderName: 'SenderPhone',
        files: items,
        cancelToken: pauseToken,
        onSessionAuthorized: (sid, tok) {
          savedSessionId = sid;
          savedLanToken = tok;
        },
        onStatusChanged: (_) {},
        onFileProgress: (_, sent) {
          if (sent > 0 && !pauseToken.isPaused) {
            pauseToken.pause();
          }
        },
      );
      fail('Expected pause exception');
    } on LanTransferException catch (e) {
      expect(e.code, 'paused');
    }

    expect(savedSessionId, isNotNull);
    expect(savedLanToken, isNotNull);

    // Resume reusing the exact session & .part offset on receiver
    await client.sendFilesToPeer(
      peer: peer,
      senderName: 'SenderPhone',
      files: items,
      resumeSessionId: savedSessionId,
      resumeLanToken: savedLanToken,
      onStatusChanged: (_) {},
      onFileProgress: (_, _) {},
    );

    final finalFile = File('${recvDir.path}/Docs/big.bin');
    expect(await finalFile.exists(), isTrue);
    expect(await finalFile.length(), fileBytes.length);
  });

  test('LocalDiscoveryService ignores stale dev_ peer echoed on own local IP even after port restart', () async {
    final backend = _MockEmitBackend();
    final service = LocalDiscoveryService(
      localDeviceId: 'dev_new_session',
      backend: backend,
      localIpsProvider: () async => ['192.168.1.42'],
    );
    addTearDown(service.dispose);

    await service.start(
      alias: 'MyPhone',
      platformName: 'android',
      advertisePort: 54001,
      fingerprint: 'fp_current',
    );

    final emitted = <List<DiscoveredPeer>>[];
    final sub = service.watchNearbyPeers().listen(emitted.add);
    addTearDown(sub.cancel);

    // 1. Stale cached self echo from older process (different dev_* ID & port, same LAN IP)
    backend.emit(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: 'dev_old_session',
          displayName: 'MyPhone',
          platform: 'android',
          address: '192.168.1.42',
          port: 49999,
          fingerprint: 'fp_old',
          lastSeen: DateTime.now(),
        ),
      ),
    );
    // 2. Real remote device on different IP
    backend.emit(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: 'dev_friend_mac',
          displayName: 'FriendMac',
          platform: 'macos',
          address: '192.168.1.88',
          port: 53318,
          fingerprint: 'fp_friend',
          lastSeen: DateTime.now(),
        ),
      ),
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(service.currentPeers.length, 1);
    expect(service.currentPeers.first.id, 'dev_friend_mac');
  });
}

class _MockEmitBackend implements LocalDiscoveryBackend {
  final _ctrl = StreamController<LocalDiscoverySignal>.broadcast();

  void emit(LocalDiscoverySignal signal) => _ctrl.add(signal);

  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Stream<LocalDiscoverySignal> get signals => _ctrl.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {}

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }
}
