import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/lan_tls_identity.dart';
import 'package:client_flutter/core/services/local_discovery_service.dart';
import 'package:client_flutter/core/services/local_lan_client.dart';
import 'package:client_flutter/core/services/local_lan_server.dart';
import 'package:client_flutter/core/utils/file_hasher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LocalLanClient rejects mismatched TLS certificate fingerprint', () async {
    final saveDir = await Directory.systemTemp.createTemp('lan_pin_recv_');
    addTearDown(() => saveDir.delete(recursive: true));

    final identity = LanTlsIdentity.generate(commonName: 'Receiver');
    final server = LocalLanServer(
      deviceId: 'recv-1',
      deviceName: 'Receiver Mac',
      platformName: 'macos',
      tlsIdentity: identity,
      saveDirectoryProvider: () async => saveDir.path,
    );
    addTearDown(server.dispose);

    final port = await server.start(
      bindAddress: InternetAddress.loopbackIPv4,
      port: 0,
    );

    final client = LocalLanClient(localDeviceId: 'send-1');
    final badPeer = DiscoveredPeer(
      id: 'recv-1',
      displayName: 'Receiver Mac',
      platform: 'macos',
      address: '127.0.0.1',
      port: port,
      lastSeen: DateTime.now(),
      fingerprint: '0' * 64,
    );

    await expectLater(
      client.verifyPeerEndpoint(badPeer),
      throwsA(
        isA<LanTransferException>().having(
          (e) => e.code,
          'code',
          'tls_pinning_failed',
        ),
      ),
    );
  });

  test('Direct LAN HTTPS transfer verifies approval, sanitizes filename, and checks SHA-256', () async {
    final sendDir = await Directory.systemTemp.createTemp('lan_send_');
    final recvDir = await Directory.systemTemp.createTemp('lan_recv_');
    addTearDown(() => sendDir.delete(recursive: true));
    addTearDown(() => recvDir.delete(recursive: true));

    final srcFile = File('${sendDir.path}/payload.txt');
    final payloadBytes = utf8.encode('Direct LAN encrypted transfer bytes!');
    await srcFile.writeAsBytes(payloadBytes);
    final expectedSha = await computeFileSha256(srcFile.path);

    final identity = LanTlsIdentity.generate(commonName: 'Receiver');
    final server = LocalLanServer(
      deviceId: 'recv-2',
      deviceName: 'Pixel LAN',
      platformName: 'android',
      tlsIdentity: identity,
      saveDirectoryProvider: () async => recvDir.path,
    );
    addTearDown(server.dispose);

    final port = await server.start(
      bindAddress: InternetAddress.loopbackIPv4,
      port: 0,
    );

    // Auto-accept when incoming session arrives in pending state
    final sub = server.watchSessions.listen((sessions) {
      for (final s in sessions) {
        if (s.status == TransferStatus.awaitingAcceptance) {
          unawaited(server.acceptSession(s.sessionId));
        }
      }
    });
    addTearDown(sub.cancel);

    final client = LocalLanClient(localDeviceId: 'send-2');
    final peer = DiscoveredPeer(
      id: 'recv-2',
      displayName: 'Pixel LAN',
      platform: 'android',
      address: '127.0.0.1',
      port: port,
      lastSeen: DateTime.now(),
      fingerprint: identity.fingerprintSha256,
    );

    final statuses = <TransferStatus>[];
    var latestBytes = 0;

    await client.sendFilesToPeer(
      peer: peer,
      senderName: 'MacBook Air',
      files: [
        TransferFileItem(
          id: 'f-lan-1',
          name: '../../evil/payload.txt',
          sizeBytes: payloadBytes.length,
          localPath: srcFile.path,
        ),
      ],
      onStatusChanged: statuses.add,
      onFileProgress: (_, sent) => latestBytes = sent,
      decisionPollInterval: const Duration(milliseconds: 30),
    );

    expect(statuses, contains(TransferStatus.awaitingAcceptance));
    expect(statuses, contains(TransferStatus.transferring));
    expect(statuses.last, TransferStatus.completed);
    expect(latestBytes, payloadBytes.length);

    final receivedFile = File('${recvDir.path}/payload.txt');
    expect(await receivedFile.exists(), isTrue);
    expect(await receivedFile.readAsBytes(), payloadBytes);
    expect(await computeFileSha256(receivedFile.path), expectedSha);
  });

  test('Direct LAN transfer aborts cleanly when recipient rejects', () async {
    final sendDir = await Directory.systemTemp.createTemp('lan_rej_send_');
    final recvDir = await Directory.systemTemp.createTemp('lan_rej_recv_');
    addTearDown(() => sendDir.delete(recursive: true));
    addTearDown(() => recvDir.delete(recursive: true));

    final srcFile = File('${sendDir.path}/doc.txt');
    await srcFile.writeAsString('should not transfer');

    final identity = LanTlsIdentity.generate(commonName: 'Receiver');
    final server = LocalLanServer(
      deviceId: 'recv-3',
      deviceName: 'Rejecting Peer',
      platformName: 'linux',
      tlsIdentity: identity,
      saveDirectoryProvider: () async => recvDir.path,
    );
    addTearDown(server.dispose);

    final port = await server.start(
      bindAddress: InternetAddress.loopbackIPv4,
      port: 0,
    );

    final sub = server.watchSessions.listen((sessions) {
      for (final s in sessions) {
        if (s.status == TransferStatus.awaitingAcceptance) {
          server.rejectSession(s.sessionId);
        }
      }
    });
    addTearDown(sub.cancel);

    final client = LocalLanClient(localDeviceId: 'send-3');
    final peer = DiscoveredPeer(
      id: 'recv-3',
      displayName: 'Rejecting Peer',
      platform: 'linux',
      address: '127.0.0.1',
      port: port,
      lastSeen: DateTime.now(),
      fingerprint: identity.fingerprintSha256,
    );

    await expectLater(
      client.sendFilesToPeer(
        peer: peer,
        senderName: 'MacBook Air',
        files: [
          TransferFileItem(
            id: 'f-lan-2',
            name: 'doc.txt',
            sizeBytes: await srcFile.length(),
            localPath: srcFile.path,
          ),
        ],
        onStatusChanged: (_) {},
        onFileProgress: (_, _) {},
        decisionPollInterval: const Duration(milliseconds: 30),
      ),
      throwsA(
        isA<LanTransferException>().having((e) => e.code, 'code', 'rejected'),
      ),
    );
    expect(await File('${recvDir.path}/doc.txt').exists(), isFalse);
  });

  test('Dual-stack LAN server & fallback candidate addresses recover reachable peer', () async {
    final ordered = collectCandidateAddresses(
      hostAddresses: ['fe80::1%en0', '169.254.10.2', '192.168.1.45', '127.0.0.1'],
      hostname: 'MyMac.local',
    );
    expect(ordered, ['192.168.1.45', '169.254.10.2', 'MyMac.local', 'fe80::1%en0']);

    final saveDir = await Directory.systemTemp.createTemp('lan_dual_recv_');
    addTearDown(() => saveDir.delete(recursive: true));

    final identity = LanTlsIdentity.generate(commonName: 'DualStack Peer');
    final server = LocalLanServer(
      deviceId: 'recv-dual',
      deviceName: 'DualStack Peer',
      platformName: 'macos',
      tlsIdentity: identity,
      saveDirectoryProvider: () async => saveDir.path,
    );
    addTearDown(server.dispose);

    final port = await server.start(port: 0);
    final client = LocalLanClient(localDeviceId: 'send-dual');
    final peer = DiscoveredPeer(
      id: 'recv-dual',
      displayName: 'DualStack Peer',
      platform: 'macos',
      address: '198.51.100.254', // Unreachable primary (TEST-NET-2)
      fallbackAddresses: ['127.0.0.1'],
      port: port,
      lastSeen: DateTime.now(),
      fingerprint: identity.fingerprintSha256,
    );

    final info = await client.verifyPeerEndpoint(peer);
    expect(info['device_id'], 'recv-dual');
  });
}
