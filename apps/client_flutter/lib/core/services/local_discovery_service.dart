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
    final attrs = service.attributes;
    final txtIps = (attrs['ips'] ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final candidates = collectCandidateAddresses(
      hostAddresses: [...service.hostAddresses, ...txtIps],
      hostname: service.hostname,
    );
    if (candidates.isEmpty || service.port <= 0) return;

    final peerId =
        attrs['device_id'] ?? '${service.name}@${candidates.first}:${service.port}';
    final alias = attrs['alias'] ?? service.name;
    final platform = attrs['platform'] ?? 'unknown';
    final fingerprint = attrs['fp'];

    _controller.add(
      PeerUpsertedSignal(
        DiscoveredPeer(
          id: peerId,
          displayName: alias,
          platform: platform,
          address: candidates.first,
          fallbackAddresses: candidates.skip(1).toList(),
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

/// Collects candidate LAN addresses ordered from most reliable to fallback.
List<String> collectCandidateAddresses({
  required List<String> hostAddresses,
  String? hostname,
}) {
  final seen = <String>{};
  final raw = <String>[];
  for (final item in hostAddresses) {
    final addr = item.trim();
    if (addr.isEmpty || addr == '127.0.0.1' || addr == '::1') continue;
    if (seen.add(addr)) raw.add(addr);
  }

  final lanIpv4 = <String>[];
  final otherIpv4 = <String>[];
  final linkLocalIpv4 = <String>[];
  final ipv6 = <String>[];

  for (final addr in raw) {
    if (addr.contains(':')) {
      ipv6.add(addr);
    } else if (addr.startsWith('169.254.')) {
      linkLocalIpv4.add(addr);
    } else if (_isPrivateIpv4(addr)) {
      lanIpv4.add(addr);
    } else {
      otherIpv4.add(addr);
    }
  }

  final ordered = <String>[...lanIpv4, ...otherIpv4, ...linkLocalIpv4];
  final trimmedHost = hostname?.trim();
  if (trimmedHost != null &&
      trimmedHost.isNotEmpty &&
      seen.add(trimmedHost)) {
    ordered.add(trimmedHost);
  }
  ordered.addAll(ipv6);
  return ordered;
}

bool _isPrivateIpv4(String addr) {
  if (addr.startsWith('192.168.') || addr.startsWith('10.')) return true;
  final parts = addr.split('.');
  if (parts.length == 4 && parts[0] == '172') {
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }
  return false;
}

/// Picks the best reachable LAN address from resolved mDNS host addresses.
String? selectPreferredAddress({
  required List<String> hostAddresses,
  String? hostname,
}) {
  final candidates = collectCandidateAddresses(
    hostAddresses: hostAddresses,
    hostname: hostname,
  );
  return candidates.isEmpty ? null : candidates.first;
}

/// High-level local discovery & advertisement service implementing [LocalDiscoveryPort].
class LocalDiscoveryService implements LocalDiscoveryPort {
  LocalDiscoveryService({
    required this.localDeviceId,
    LocalDiscoveryBackend? backend,
    Future<List<String>> Function()? localIpsProvider,
    this.peerStaleTimeout = const Duration(seconds: 90),
  })  : _backend = backend ?? BonsoirDiscoveryBackend(),
        _localIpsProvider = localIpsProvider ??
            (backend == null
                ? _collectLocalIpv4Addresses
                : (() async => const []));

  String localDeviceId;
  final LocalDiscoveryBackend _backend;
  final Future<List<String>> Function() _localIpsProvider;
  final Duration peerStaleTimeout;

  final StreamController<List<DiscoveredPeer>> _peersController =
      StreamController<List<DiscoveredPeer>>.broadcast();
  final Map<String, DiscoveredPeer> _peers = {};
  StreamSubscription<LocalDiscoverySignal>? _signalSub;
  Timer? _pruneTimer;
  Set<String> _knownLocalIps = const {};
  int? _activeAdvertisePort;
  String? _activeFingerprint;

  DiscoveryStatus _status = DiscoveryStatus.stopped;
  String? _statusDetail;

  DiscoveryStatus get status => _status;
  String? get statusDetail => _statusDetail;
  List<String> get knownLocalIps => List.unmodifiable(_knownLocalIps);
  List<DiscoveredPeer> get currentPeers =>
      List.unmodifiable(_sortedPeers());

  void upsertManualPeer(DiscoveredPeer peer) {
    if (peer.id == localDeviceId) return;
    _peers[peer.id] = peer;
    _peersController.add(_sortedPeers());
  }

  void updateLocalDeviceId(String id) {
    final cleaned = id.trim();
    if (cleaned.isNotEmpty) {
      localDeviceId = cleaned;
      _peers.remove(cleaned);
    }
  }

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
      final localIps = await _localIpsProvider();
      _knownLocalIps = localIps.toSet();
      _activeAdvertisePort = advertisePort;
      _activeFingerprint = fingerprint;
      await _backend.startBroadcast(
        serviceName: 'FileShare-$alias',
        port: advertisePort,
        attributes: {
          'device_id': localDeviceId,
          'alias': alias,
          'platform': platformName,
          'fp': ?fingerprint,
          if (localIps.isNotEmpty) 'ips': localIps.join(','),
          'v': '1',
        },
      );
      await _backend.startDiscovery();
      _pruneTimer?.cancel();
      _pruneTimer = Timer.periodic(
        const Duration(seconds: 20),
        (_) => pruneStalePeers(),
      );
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
    _pruneTimer?.cancel();
    _pruneTimer = null;
    await _signalSub?.cancel();
    _signalSub = null;
    await _backend.stopDiscovery();
    await _backend.stopBroadcast();
    _peers.clear();
    _status = DiscoveryStatus.stopped;
    _statusDetail = null;
    _peersController.add(const []);
  }

  bool _isSelfEchoPeer(DiscoveredPeer peer) {
    if (peer.id == localDeviceId) return true;
    if (_activeFingerprint != null &&
        peer.fingerprint != null &&
        peer.fingerprint!.toLowerCase() == _activeFingerprint!.toLowerCase()) {
      return true;
    }
    if (_knownLocalIps.isNotEmpty) {
      final peerIps = [peer.address, ...peer.fallbackAddresses];
      final sharesLocalIp = peerIps.any(_knownLocalIps.contains);
      if (sharesLocalIp &&
          (_activeAdvertisePort == null || peer.port == _activeAdvertisePort)) {
        return true;
      }
      // Also ignore stale cached sessions from the same NIC on a previously restarted port
      if (sharesLocalIp &&
          peer.id.startsWith('dev_') &&
          _activeAdvertisePort != null &&
          peer.port != _activeAdvertisePort) {
        return true;
      }
    }
    return false;
  }

  void pruneStalePeers([DateTime? nowOverride]) {
    final cutoff = (nowOverride ?? DateTime.now()).subtract(peerStaleTimeout);
    final before = _peers.length;
    _peers.removeWhere((_, peer) => peer.lastSeen.isBefore(cutoff));
    if (_peers.length != before) {
      _peersController.add(_sortedPeers());
    }
  }

  void _handleSignal(LocalDiscoverySignal signal) {
    switch (signal) {
      case PeerUpsertedSignal(:final peer):
        if (_isSelfEchoPeer(peer)) return; // Ignore own or stale local-IP mDNS echo
        _peers[peer.id] = peer;
        _peersController.add(_sortedPeers());
      case PeerLostSignal(:final peerIdOrServiceName):
        _peers.removeWhere(
          (id, peer) =>
              id == peerIdOrServiceName ||
              'FileShare-${peer.displayName}' == peerIdOrServiceName ||
              'F-Share-${peer.displayName}' == peerIdOrServiceName,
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

Future<List<String>> _collectLocalIpv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    final ips = <String>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address.trim();
        if (ip.isNotEmpty && !ip.startsWith('127.') && !ips.contains(ip)) {
          ips.add(ip);
        }
      }
    }
    return ips;
  } catch (_) {
    return const [];
  }
}
