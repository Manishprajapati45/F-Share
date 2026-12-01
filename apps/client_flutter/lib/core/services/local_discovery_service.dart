import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import '../models/transfer_models.dart';
import 'transfer_engine.dart';

const String kMdnsServiceType = '_fileshare._tcp';

enum DiscoveryStatus {
  stopped,
  starting,
  active,
  unsupported,
  error,
}

sealed class LocalDiscoverySignal {
  const LocalDiscoverySignal();
}

class PeerUpsertedSignal extends LocalDiscoverySignal {
  const PeerUpsertedSignal(this.peer);
  final DiscoveredPeer peer;
}

class PeerLostSignal extends LocalDiscoverySignal {
  const PeerLostSignal(this.peerIdOrServiceName);
  final String peerIdOrServiceName;
}

abstract class LocalDiscoveryBackend {
  bool get isSupportedOnCurrentPlatform;
  Stream<LocalDiscoverySignal> get signals;

  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  });

  Future<void> stopBroadcast();

  Future<void> startDiscovery();

  Future<void> stopDiscovery();

  Future<void> dispose();
}

/// Real OS mDNS/DNS-SD backend backed by Bonsoir (macOS, iOS, Android, Windows, Linux).
class BonsoirDiscoveryBackend implements LocalDiscoveryBackend {
  final StreamController<LocalDiscoverySignal> _controller =
      StreamController<LocalDiscoverySignal>.broadcast();

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;

  @override
  bool get isSupportedOnCurrentPlatform {
    if (kIsWeb) return false;
    return Platform.isMacOS ||
        Platform.isIOS ||
        Platform.isAndroid ||
        Platform.isWindows ||
        Platform.isLinux;
  }

  @override
  Stream<LocalDiscoverySignal> get signals => _controller.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    await stopBroadcast();
    final service = BonsoirService(
      name: serviceName,
      type: kMdnsServiceType,
      port: port,
      attributes: attributes,
    );
    final broadcast = BonsoirBroadcast(service: service, printLogs: kDebugMode);
    _broadcast = broadcast;
    await broadcast.initialize();
    await broadcast.start();
  }

  @override
  Future<void> stopBroadcast() async {
    final active = _broadcast;
    _broadcast = null;
    if (active != null) {
      await active.stop();
    }
  }

  @override
  Future<void> startDiscovery() async {
    await stopDiscovery();
    final discovery = BonsoirDiscovery(
      type: kMdnsServiceType,
      printLogs: kDebugMode,
    );
    _discovery = discovery;
    await discovery.initialize();

    _discoverySub = discovery.eventStream?.listen((event) {
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          event.service.resolve(discovery.serviceResolver);
        case BonsoirDiscoveryServiceResolvedEvent():
          _emitPeer(event.service);
        case BonsoirDiscoveryServiceUpdatedEvent():
          _emitPeer(event.service);
        case BonsoirDiscoveryServiceLostEvent():
          final id = event.service.attributes['device_id'] ?? event.service.name;
          _controller.add(PeerLostSignal(id));
        case BonsoirDiscoveryStartedEvent():
        case BonsoirDiscoveryStoppedEvent():
        case BonsoirDiscoveryServiceResolveFailedEvent():
        case BonsoirDiscoveryUnknownEvent():
          break;
      }
    });

    await discovery.start();
  }

  void _emitPeer(BonsoirService service) {
    final address = selectPreferredAddress(
      hostAddresses: service.hostAddresses,
      hostname: service.hostname,
    );
    if (address == null || service.port <= 0) return;

    final attrs = service.attributes;
    final peerId = attrs['device_id'] ?? '${service.name}@$address:${service.port}';
    final alias = attrs['alias'] ?? service.name;
    final platform = attrs['platform'] ?? 'unknown';
    final fingerprint = attrs['fp'];

    _controller.add(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: peerId,
          displayName: alias,
          platform: platform,
          address: address,
          port: service.port,
          lastSeen: DateTime.now(),
          fingerprint: fingerprint,
        ),
      ),
    );
  }

  @override
  Future<void> stopDiscovery() async {
    await _discoverySub?.cancel();
    _discoverySub = null;
    final active = _discovery;
    _discovery = null;
    if (active != null) {
      await active.stop();
    }
  }

  @override
  Future<void> dispose() async {
    await stopDiscovery();
    await stopBroadcast();
    await _controller.close();
  }
}

/// Picks the best reachable LAN address from resolved mDNS host addresses.
String? selectPreferredAddress({
  required List<String> hostAddresses,
  String? hostname,
}) {
  final valid = hostAddresses
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty && a != '127.0.0.1' && a != '::1')
      .toList();
  for (final addr in valid) {
    if (!addr.contains(':')) {
      return addr; // Prefer IPv4 on LAN
    }
  }
  if (valid.isNotEmpty) return valid.first;
  if (hostname != null && hostname.trim().isNotEmpty) {
    return hostname.trim();
  }
  return null;
}

/// High-level local discovery & advertisement service implementing [LocalDiscoveryPort].
class LocalDiscoveryService implements LocalDiscoveryPort {
  LocalDiscoveryService({
    required this.localDeviceId,
    LocalDiscoveryBackend? backend,
  }) : _backend = backend ?? BonsoirDiscoveryBackend();

  final String localDeviceId;
  final LocalDiscoveryBackend _backend;

  final StreamController<List<DiscoveredPeer>> _peersController =
      StreamController<List<DiscoveredPeer>>.broadcast();
  final Map<String, DiscoveredPeer> _peers = {};
  StreamSubscription<LocalDiscoverySignal>? _signalSub;

  DiscoveryStatus _status = DiscoveryStatus.stopped;
  String? _statusDetail;

  DiscoveryStatus get status => _status;
  String? get statusDetail => _statusDetail;
  List<DiscoveredPeer> get currentPeers =>
      List.unmodifiable(_sortedPeers());

  @override
  bool get isSupportedOnCurrentPlatform =>
      _backend.isSupportedOnCurrentPlatform;

  @override
  Stream<List<DiscoveredPeer>> watchNearbyPeers() => _peersController.stream;

  Future<void> start({
    required String alias,
    required String platformName,
    required int advertisePort,
    String? fingerprint,
  }) async {
    if (!isSupportedOnCurrentPlatform) {
      _status = DiscoveryStatus.unsupported;
      _statusDetail =
          'mDNS LAN discovery is not supported on web browsers; use Cloud Transfer instead.';
      return;
    }

    _status = DiscoveryStatus.starting;
    _statusDetail = null;

    await _signalSub?.cancel();
    _signalSub = _backend.signals.listen(_handleSignal);

    try {
      await _backend.startBroadcast(
        serviceName: 'FileShare-$alias',
        port: advertisePort,
        attributes: {
          'device_id': localDeviceId,
          'alias': alias,
          'platform': platformName,
          'fp': ?fingerprint,
          'v': '1',
        },
      );
      await _backend.startDiscovery();
      _status = DiscoveryStatus.active;
      _statusDetail = 'Broadcasting & scanning on local Wi-Fi/LAN';
    } catch (e) {
      _status = DiscoveryStatus.error;
      _statusDetail =
          'Local network discovery failed (check Local Network / Wi-Fi permissions): $e';
      rethrow;
    }
  }

  @override
  Future<void> startDiscovery() async {
    await start(
      alias: 'FileShare Device',
      platformName: kIsWeb ? 'web' : Platform.operatingSystem,
      advertisePort: 53318,
    );
  }

  @override
  Future<void> stopDiscovery() async {
    await _signalSub?.cancel();
    _signalSub = null;
    await _backend.stopDiscovery();
    await _backend.stopBroadcast();
    _peers.clear();
    _status = DiscoveryStatus.stopped;
    _statusDetail = null;
    _peersController.add(const []);
  }

  void _handleSignal(LocalDiscoverySignal signal) {
    switch (signal) {
      case PeerUpsertedSignal(:final peer):
        if (peer.id == localDeviceId) return; // Ignore own mDNS echo
        _peers[peer.id] = peer;
        _peersController.add(_sortedPeers());
      case PeerLostSignal(:final peerIdOrServiceName):
        _peers.removeWhere(
          (id, peer) =>
              id == peerIdOrServiceName ||
              'FileShare-${peer.displayName}' == peerIdOrServiceName,
        );
        _peersController.add(_sortedPeers());
    }
  }

  List<DiscoveredPeer> _sortedPeers() {
    final list = _peers.values.toList();
    list.sort((a, b) => a.displayName.compareTo(b.displayName));
    return list;
  }

  Future<void> dispose() async {
    await stopDiscovery();
    await _backend.dispose();
    await _peersController.close();
  }
}
