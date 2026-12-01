import 'dart:async';

import 'package:client_flutter/app/app.dart';
import 'package:client_flutter/app/navigation/app_destinations.dart';
import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/local_discovery_service.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeDiscoveryBackend implements LocalDiscoveryBackend {
  final StreamController<LocalDiscoverySignal> _controller =
      StreamController<LocalDiscoverySignal>.broadcast();

  bool failOnStart = false;
  String? startedServiceName;
  Map<String, String>? startedAttributes;

  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Stream<LocalDiscoverySignal> get signals => _controller.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    if (failOnStart) {
      throw StateError('Local Network permission denied');
    }
    startedServiceName = serviceName;
    startedAttributes = attributes;
  }

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> stopDiscovery() async {}

  void emit(LocalDiscoverySignal signal) => _controller.add(signal);

  @override
  Future<void> dispose() => _controller.close();
}

void main() {
  test('selectPreferredAddress prefers LAN IPv4 and skips loopback', () {
    expect(
      selectPreferredAddress(
        hostAddresses: ['127.0.0.1', '::1', 'fe80::1', '192.168.1.42'],
      ),
      '192.168.1.42',
    );
    expect(
      selectPreferredAddress(hostAddresses: ['127.0.0.1'], hostname: 'peer.local'),
      'peer.local',
    );
  });

  test('LocalDiscoveryService ignores self, sorts peers, and removes lost peers', () async {
    final backend = _FakeDiscoveryBackend();
    final service = LocalDiscoveryService(
      localDeviceId: 'my-device-1',
      backend: backend,
    );
    addTearDown(service.dispose);

    final snapshots = <List<DiscoveredPeer>>[];
    final sub = service.watchNearbyPeers().listen(snapshots.add);
    addTearDown(sub.cancel);

    await service.start(
      alias: 'MacBook M5',
      platformName: 'macos',
      advertisePort: 53318,
      fingerprint: 'fp123',
    );
    expect(service.status, DiscoveryStatus.active);
    expect(backend.startedServiceName, 'FileShare-MacBook M5');
    expect(backend.startedAttributes?['fp'], 'fp123');

    // Self-echo must be ignored
    backend.emit(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: 'my-device-1',
          displayName: 'MacBook M5',
          platform: 'macos',
          address: '192.168.1.10',
          port: 53318,
          lastSeen: DateTime.now(),
        ),
      ),
    );
    // Remote peer appears
    backend.emit(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: 'peer-android-1',
          displayName: 'Pixel 9',
          platform: 'android',
          address: '192.168.1.55',
          port: 53318,
          lastSeen: DateTime.now(),
        ),
      ),
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(service.currentPeers.length, 1);
    expect(service.currentPeers.first.displayName, 'Pixel 9');

    // Peer lost removes it cleanly
    backend.emit(const PeerLostSignal('peer-android-1'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(service.currentPeers, isEmpty);
  });

  testWidgets('NearbyScreen displays discovered peers and lets user select one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _FakeDiscoveryBackend();
    final discovery = LocalDiscoveryService(
      localDeviceId: 'local-1',
      backend: backend,
    );
    final appState = AppState(localDiscovery: discovery);
    addTearDown(appState.dispose);

    await appState.startLocalDiscovery();
    backend.emit(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: 'peer-2',
          displayName: 'Workstation Linux',
          platform: 'linux',
          address: '192.168.1.99',
          port: 53318,
          lastSeen: DateTime.now(),
        ),
      ),
    );
    await tester.pump();

    appState.navigateTo(AppRouteId.nearby.index);
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(find.text('Workstation Linux'), findsOneWidget);
    expect(find.textContaining('192.168.1.99:53318'), findsOneWidget);

    await tester.tap(find.text('Select Peer'));
    await tester.pumpAndSettle();
    expect(appState.selectedLanPeer?.id, 'peer-2');
    expect(appState.selectedDestinationIndex, AppRouteId.send.index);
  });
}
