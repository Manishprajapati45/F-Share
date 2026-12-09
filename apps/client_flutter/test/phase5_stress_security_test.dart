import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/cloud_api_client.dart';
import 'package:client_flutter/core/services/lan_tls_identity.dart';
import 'package:client_flutter/core/services/local_lan_client.dart';
import 'package:client_flutter/core/services/local_lan_server.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('16 MiB LAN stream supports pause, .part checkpoint resume, and SHA-256 match', () async {
    final sendDir = await Directory.systemTemp.createTemp('fshare_16mb_send_');
    final recvDir = await Directory.systemTemp.createTemp('fshare_16mb_recv_');
    addTearDown(() async {
      if (await sendDir.exists()) await sendDir.delete(recursive: true);
      if (await recvDir.exists()) await recvDir.delete(recursive: true);
    });

    const totalSize = 16 * 1024 * 1024;
    final bigFile = File('${sendDir.path}/large_video_sample.bin');
    final sink = bigFile.openWrite();
    final chunk = Uint8List.fromList(List.generate(64 * 1024, (i) => (i * 7 + 13) & 0xFF));
    for (var written = 0; written < totalSize; written += chunk.length) {
      sink.add(chunk);
    }
    await sink.flush();
    await sink.close();

    final expectedSha = await sha256.bind(bigFile.openRead()).first;
    final serverId = LanTlsIdentity.generate(commonName: 'StressReceiver');
    final server = LocalLanServer(
      deviceId: 'stress_recv',
      deviceName: 'StressReceiver',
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

    final client = LocalLanClient(localDeviceId: 'stress_send');
    final peer = DiscoveredPeer(
      id: 'stress_recv',
      displayName: 'StressReceiver',
      platform: 'macos',
      address: '127.0.0.1',
      port: port,
      fingerprint: serverId.fingerprintSha256,
      lastSeen: DateTime.now(),
    );

    final items = [
      TransferFileItem(
        id: 'file_16mb',
        name: 'large_video_sample.bin',
        relativePath: 'Stress/2026/large_video_sample.bin',
        sizeBytes: totalSize,
        sha256: expectedSha.toString(),
        localPath: bigFile.path,
      ),
    ];

    String? sid;
    String? tok;
    final pauseToken = TransferCancelToken();
    try {
      await client.sendFilesToPeer(
        peer: peer,
        senderName: 'StressSender',
        files: items,
        cancelToken: pauseToken,
        onSessionAuthorized: (s, t) {
          sid = s;
          tok = t;
        },
        onStatusChanged: (_) {},
        onFileProgress: (_, sent) {
          if (sent >= 2 * 1024 * 1024 && !pauseToken.isPaused) {
            pauseToken.pause();
          }
        },
      );
      fail('Expected pause at >= 2 MiB');
    } on LanTransferException catch (e) {
      expect(e.code, 'paused');
    }

    final partFile = File('${recvDir.path}/Stress/2026/large_video_sample.bin.part');
    expect(await partFile.exists(), isTrue);
    final partialLen = await partFile.length();
    expect(partialLen, greaterThan(0));
    expect(partialLen, lessThan(totalSize));

    // Resume to 100%
    await client.sendFilesToPeer(
      peer: peer,
      senderName: 'StressSender',
      files: items,
      resumeSessionId: sid,
      resumeLanToken: tok,
      onStatusChanged: (_) {},
      onFileProgress: (_, _) {},
    );

    final outFile = File('${recvDir.path}/Stress/2026/large_video_sample.bin');
    expect(await outFile.exists(), isTrue);
    expect(await outFile.length(), totalSize);
    final actualSha = await sha256.bind(outFile.openRead()).first;
    expect(actualSha.toString(), expectedSha.toString());
  });

  test('LocalLanServer enforces auth, rejects oversized /prepare, and blocks path traversal', () async {
    final recvRoot = await Directory.systemTemp.createTemp('fshare_sec_recv_');
    final subRecv = Directory('${recvRoot.path}/inbox');
    await subRecv.create();
    addTearDown(() async {
      if (await recvRoot.exists()) await recvRoot.delete(recursive: true);
    });

    final id = LanTlsIdentity.generate(commonName: 'SecReceiver');
    final server = LocalLanServer(
      deviceId: 'sec_recv',
      deviceName: 'SecReceiver',
      platformName: 'macos',
      tlsIdentity: id,
      saveDirectoryProvider: () async => subRecv.path,
    );
    final port = await server.start(bindAddress: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(server.dispose);

    final http = HttpClient()
      ..badCertificateCallback = (_, _, _) => true;
    addTearDown(() => http.close(force: true));

    // 1. Oversized prepare (> 256 KB) -> 413 (or TCP RST when Linux closes oversized body early)
    var oversizedRejected = false;
    try {
      final bigReq = await http.postUrl(Uri.parse('https://127.0.0.1:$port/lan/v1/prepare'));
      bigReq.write('A' * (300 * 1024));
      final bigResp = await bigReq.close();
      await bigResp.drain<void>();
      oversizedRejected = bigResp.statusCode == HttpStatus.requestEntityTooLarge;
    } on SocketException {
      oversizedRejected = true;
    } on HttpException {
      oversizedRejected = true;
    }
    expect(oversizedRejected, isTrue);

    // 2. Prepare with malicious traversal filename & relative_path -> safely stripped inside subRecv
    final payload = utf8.encode('safe bytes despite bad name');
    final digest = sha256.convert(payload).toString();
    final prepReq = await http.postUrl(Uri.parse('https://127.0.0.1:$port/lan/v1/prepare'));
    prepReq.write(jsonEncode({
      'session_id': 'sec_sess_1',
      'sender_id': 'attacker',
      'sender_name': 'Mallory',
      'files': [
        {
          'file_id': 'f1',
          'name': '../../../outside.sh',
          'relative_path': '../../etc/cron.d/evil',
          'size_bytes': payload.length,
          'sha256': digest,
        },
      ],
    }));
    final prepResp = await prepReq.close();
    await prepResp.drain<void>();
    expect(prepResp.statusCode, HttpStatus.accepted);

    // 3. Unauthorized upload without bearer token -> 401
    final unauthUp = await http.postUrl(
      Uri.parse('https://127.0.0.1:$port/lan/v1/sessions/sec_sess_1/upload?file_id=f1'),
    );
    unauthUp.add(payload);
    final unauthResp = await unauthUp.close();
    await unauthResp.drain<void>();
    expect(unauthResp.statusCode, HttpStatus.unauthorized);

    // 4. Accept session and upload -> verify written strictly inside subRecv, never outside
    await server.acceptSession('sec_sess_1');
    final decReq = await http.getUrl(
      Uri.parse('https://127.0.0.1:$port/lan/v1/sessions/sec_sess_1/decision'),
    );
    final decResp = await decReq.close();
    final token = (jsonDecode(await utf8.decoder.bind(decResp).join()) as Map<String, dynamic>)['token'] as String;

    final authUp = await http.postUrl(
      Uri.parse('https://127.0.0.1:$port/lan/v1/sessions/sec_sess_1/upload?file_id=f1'),
    );
    authUp.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    authUp.add(payload);
    final authResp = await authUp.close();
    await authResp.drain<void>();
    expect(authResp.statusCode, HttpStatus.ok);

    expect(File('${recvRoot.path}/outside.sh').existsSync(), isFalse);
    expect(File('${subRecv.path}/outside.sh').existsSync(), isTrue);
  });

  test('CloudApiClient.downloadAndVerifyFile pauses into .part, resumes via Range, and rejects tampered SHA-256', () async {
    final tempDir = await Directory.systemTemp.createTemp('fshare_range_dl_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final fullData = Uint8List.fromList(List.generate(64 * 1024, (i) => (i * 3) & 0xFF));
    final expectedSha = sha256.convert(fullData).toString();
    final rangeHeaders = <String?>[];

    final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => srv.close(force: true));

    srv.listen((req) async {
      try {
        final range = req.headers.value('range');
        rangeHeaders.add(range);
        if (range == null) {
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = fullData.length;
          // Drip 2 KB chunks cleanly so pause triggers deterministically before EOF
          for (var off = 0; off < fullData.length; off += 2048) {
            req.response.add(fullData.sublist(off, off + 2048));
            await req.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          await req.response.close();
        } else {
          final match = RegExp(r'bytes=(\d+)-').firstMatch(range);
          final start = int.parse(match!.group(1)!);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set('Content-Range', 'bytes $start-${fullData.length - 1}/${fullData.length}');
          req.response.contentLength = fullData.length - start;
          req.response.add(fullData.sublist(start));
          await req.response.close();
        }
      } catch (_) {
        // Expected Broken pipe / aborted socket when TransferPausedException cancels download mid-stream
      }
    });

    final api = CloudApiClient(baseUrl: 'http://127.0.0.1:${srv.port}');
    final dest = '${tempDir.path}/resumed.bin';
    final url = 'http://127.0.0.1:${srv.port}/download';
    final pauseToken = TransferCancelToken();

    await expectLater(
      api.downloadAndVerifyFile(
        downloadUrl: url,
        destinationPath: dest,
        expectedSha256: expectedSha,
        cancelToken: pauseToken,
        onProgress: (received) {
          if (received >= 4096 && !pauseToken.isPaused) {
            pauseToken.pause();
          }
        },
      ),
      throwsA(isA<TransferPausedException>()),
    );
    expect(File('$dest.part').existsSync(), isTrue);

    final verified = await api.downloadAndVerifyFile(
      downloadUrl: url,
      destinationPath: dest,
      expectedSha256: expectedSha,
      onProgress: (_) {},
    );
    expect(verified, expectedSha);
    expect(rangeHeaders.length, 2);
    expect(rangeHeaders[0], isNull);
    expect(rangeHeaders[1], startsWith('bytes='));
    expect(File(dest).readAsBytesSync(), fullData);

    // Tampered expected SHA-256 must fail and never write destination file
    final badDest = '${tempDir.path}/tampered.bin';
    await expectLater(
      api.downloadAndVerifyFile(
        downloadUrl: url,
        destinationPath: badDest,
        expectedSha256: '0' * 64,
        onProgress: (_) {},
      ),
      throwsA(isA<CloudApiException>()),
    );
    expect(File(badDest).existsSync(), isFalse);
  });

  test('AppState.syncServerHistory preserves local Completed status when server status is downloading or ready', () async {
    final dlBytes = utf8.encode('history-test-bytes');
    final dlSha = sha256.convert(dlBytes).toString();

    final mockClient = MockClient((req) async {
      final p = req.url.path;
      if (req.method == 'POST' && p == '/api/v1/auth/otp/request') {
        return http.Response(jsonEncode({'email': 'u@gmail.com', 'expires_in_seconds': 600, 'delivery': 'console_dev', 'dev_otp': '111222'}), 200);
      }
      if (req.method == 'POST' && p == '/api/v1/auth/otp/verify') {
        return http.Response(jsonEncode({'access_token': 'tok', 'expires_at': '2027-01-01T00:00:00Z', 'user': {'user_id': 'u1', 'email': 'u@gmail.com', 'display_name': 'U'}}), 200);
      }
      if (req.method == 'GET' && p == '/api/v1/transfers/inbox') {
        return http.Response(jsonEncode({'email': 'u@gmail.com', 'transfers': []}), 200);
      }
      if (req.method == 'GET' && p == '/api/v1/transfers/t_hist_1') {
        return http.Response(
          jsonEncode({
            'transfer_id': 't_hist_1',
            'role': 'recipient',
            'sender_label': 'MacSender',
            'mode': 'cloud',
            'status': 'ready',
            'max_downloads': 5,
            'download_count': 0,
            'file_count': 1,
            'requires_password': false,
            'password_verified': true,
            'expires_at': '2027-01-01T00:00:00Z',
            'created_at': '2026-12-09T00:00:00Z',
            'files': [
              {'file_id': 'f1', 'original_name': 'doc.txt', 'size_bytes': dlBytes.length, 'mime_type': 'text/plain', 'sha256': dlSha, 'upload_status': 'uploaded', 'is_risky': false}
            ],
            'events': [],
          }),
          200,
        );
      }
      if (req.method == 'POST' && p == '/api/v1/transfers/t_hist_1/accept') {
        return http.Response(jsonEncode({'ok': true}), 200);
      }
      if (req.method == 'POST' && p == '/api/v1/transfers/t_hist_1/download-authorizations') {
        return http.Response(
          jsonEncode({
            'files': [
              {'file_id': 'f1', 'original_name': 'doc.txt', 'size_bytes': dlBytes.length, 'mime_type': 'text/plain', 'sha256': dlSha, 'is_risky': false, 'download_url': 'http://localhost:9000/dl/f1'}
            ],
          }),
          200,
        );
      }
      if (req.method == 'GET' && p == '/dl/f1') {
        return http.Response.bytes(dlBytes, 200, headers: {'content-length': '${dlBytes.length}'});
      }
      if (req.method == 'GET' && p == '/api/v1/transfers/history') {
        return http.Response(
          jsonEncode({
            'transfers': [
              {
                'transfer_id': 't_hist_1',
                'direction': 'receive',
                'mode': 'cloud',
                'sender_label': 'MacSender',
                'status': 'downloading',
                'created_at': '2026-12-09T00:00:00Z',
                'expires_at': '2027-01-01T00:00:00Z',
                'download_count': 1,
                'max_downloads': 5,
              }
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final appState = AppState(cloudClient: CloudApiClient(baseUrl: 'http://localhost:8000', httpClient: mockClient));
    addTearDown(appState.dispose);
    await appState.verifyEmailOtp(email: 'u@gmail.com', otp: '111222');

    final dlOut = await Directory.systemTemp.createTemp('fshare_hist_dl_');
    addTearDown(() async {
      if (await dlOut.exists()) await dlOut.delete(recursive: true);
    });
    await appState.inspectIncomingTransfer(transferId: 't_hist_1', token: 'rtok');
    final ok = await appState.acceptAndDownloadIncomingTransfer(customSaveDirectory: dlOut.path);
    expect(ok, isTrue);
    expect(appState.transferHistory.first.status, TransferStatus.completed);

    await appState.syncServerHistory();
    expect(appState.transferHistory.first.status, TransferStatus.completed);
    expect(appState.transferHistory.first.downloadCount, 1);
  });
}
