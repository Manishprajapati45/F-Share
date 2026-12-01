import '../models/transfer_models.dart';

/// Transport-agnostic interface for Cloud/Server transfers (implemented in Phase 5-7).
abstract class CloudTransferPort {
  bool get isConfigured;

  Future<TransferSession> createCloudTransfer({
    required List<TransferFileItem> files,
    required Duration ttl,
    String? password,
  });

  Future<TransferSession?> inspectTransfer({
    required String transferIdOrCode,
    required String token,
  });
}

/// Interface for mDNS/DNS-SD discovery (implemented in Phase 8).
abstract class LocalDiscoveryPort {
  bool get isSupportedOnCurrentPlatform;
  Stream<List<DiscoveredPeer>> watchNearbyPeers();
  Future<void> startDiscovery();
  Future<void> stopDiscovery();
}

/// Interface for direct encrypted LAN transfers (implemented in Phase 9).
abstract class LocalTransferPort {
  bool get isServerRunning;
  Future<void> sendDirectToPeer({
    required DiscoveredPeer peer,
    required List<TransferFileItem> files,
  });
}

/// Recommends the best route without ever silently switching away from Local to Cloud.
TransferMode recommendTransferMode({
  required TransferMode userPreference,
  required bool peerReachableOnLan,
  required bool cloudAvailable,
}) {
  if (userPreference == TransferMode.local) {
    return TransferMode.local;
  }
  if (userPreference == TransferMode.cloud) {
    return TransferMode.cloud;
  }
  if (peerReachableOnLan) {
    return TransferMode.local;
  }
  return cloudAvailable ? TransferMode.cloud : TransferMode.local;
}
