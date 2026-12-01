import 'package:flutter/foundation.dart';

enum TransferMode {
  hybrid,
  cloud,
  local,
}

enum TransferDirection {
  send,
  receive,
}

enum TransferStatus {
  draft,
  awaitingAcceptance,
  transferring,
  verifyingHash,
  completed,
  rejected,
  cancelled,
  expired,
  failed,
}

@immutable
class TransferFileItem {
  const TransferFileItem({
    required this.id,
    required this.name,
    required this.sizeBytes,
    this.mimeType = 'application/octet-stream',
    this.sha256,
    this.bytesTransferred = 0,
    this.localPath,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final String mimeType;
  final String? sha256;
  final int bytesTransferred;
  final String? localPath;

  double get progress {
    if (sizeBytes <= 0) return 0;
    return (bytesTransferred / sizeBytes).clamp(0.0, 1.0);
  }

  TransferFileItem copyWith({
    int? bytesTransferred,
    String? sha256,
    String? localPath,
  }) {
    return TransferFileItem(
      id: id,
      name: name,
      sizeBytes: sizeBytes,
      mimeType: mimeType,
      sha256: sha256 ?? this.sha256,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      localPath: localPath ?? this.localPath,
    );
  }
}

@immutable
class TransferSession {
  const TransferSession({
    required this.id,
    required this.direction,
    required this.mode,
    required this.peerName,
    required this.files,
    required this.status,
    required this.createdAt,
    this.expiresAt,
    this.shareUrl,
    this.shortCode,
    this.requiresPassword = false,
    this.errorMessage,
  });

  final String id;
  final TransferDirection direction;
  final TransferMode mode;
  final String peerName;
  final List<TransferFileItem> files;
  final TransferStatus status;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final String? shareUrl;
  final String? shortCode;
  final bool requiresPassword;
  final String? errorMessage;

  int get totalBytes =>
      files.fold(0, (sum, item) => sum + item.sizeBytes);

  int get transferredBytes =>
      files.fold(0, (sum, item) => sum + item.bytesTransferred);

  double get overallProgress {
    final total = totalBytes;
    if (total <= 0) return 0;
    return (transferredBytes / total).clamp(0.0, 1.0);
  }
}

@immutable
class DiscoveredPeer {
  const DiscoveredPeer({
    required this.id,
    required this.displayName,
    required this.platform,
    required this.address,
    required this.port,
    required this.lastSeen,
    this.isTrusted = false,
    this.isOnline = true,
  });

  final String id;
  final String displayName;
  final String platform;
  final String address;
  final int port;
  final DateTime lastSeen;
  final bool isTrusted;
  final bool isOnline;

  DiscoveredPeer copyWith({
    String? displayName,
    bool? isTrusted,
    bool? isOnline,
    DateTime? lastSeen,
  }) {
    return DiscoveredPeer(
      id: id,
      displayName: displayName ?? this.displayName,
      platform: platform,
      address: address,
      port: port,
      lastSeen: lastSeen ?? this.lastSeen,
      isTrusted: isTrusted ?? this.isTrusted,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}
