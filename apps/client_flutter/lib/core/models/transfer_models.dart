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
    this.isRisky = false,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final String mimeType;
  final String? sha256;
  final int bytesTransferred;
  final String? localPath;
  final bool isRisky;

  double get progress {
    if (sizeBytes <= 0) return 0;
    return (bytesTransferred / sizeBytes).clamp(0.0, 1.0);
  }

  TransferFileItem copyWith({
    String? id,
    int? bytesTransferred,
    String? sha256,
    String? localPath,
    bool? isRisky,
  }) {
    return TransferFileItem(
      id: id ?? this.id,
      name: name,
      sizeBytes: sizeBytes,
      mimeType: mimeType,
      sha256: sha256 ?? this.sha256,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      localPath: localPath ?? this.localPath,
      isRisky: isRisky ?? this.isRisky,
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
    this.shortCodeExpiresAt,
    this.senderToken,
    this.recipientToken,
    this.maxDownloads = 5,
    this.downloadCount = 0,
    this.fileCount = 0,
    this.requiresPassword = false,
    this.passwordVerified = true,
    this.bytesPerSecond = 0,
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
  final DateTime? shortCodeExpiresAt;
  final String? senderToken;
  final String? recipientToken;
  final int maxDownloads;
  final int downloadCount;
  final int fileCount;
  final bool requiresPassword;
  final bool passwordVerified;
  final double bytesPerSecond;
  final String? errorMessage;

  TransferSession copyWith({
    List<TransferFileItem>? files,
    TransferStatus? status,
    String? shareUrl,
    String? shortCode,
    DateTime? shortCodeExpiresAt,
    int? downloadCount,
    int? fileCount,
    bool? requiresPassword,
    bool? passwordVerified,
    double? bytesPerSecond,
    String? errorMessage,
  }) {
    return TransferSession(
      id: id,
      direction: direction,
      mode: mode,
      peerName: peerName,
      files: files ?? this.files,
      status: status ?? this.status,
      createdAt: createdAt,
      expiresAt: expiresAt,
      shareUrl: shareUrl ?? this.shareUrl,
      shortCode: shortCode ?? this.shortCode,
      shortCodeExpiresAt: shortCodeExpiresAt ?? this.shortCodeExpiresAt,
      senderToken: senderToken,
      recipientToken: recipientToken,
      maxDownloads: maxDownloads,
      downloadCount: downloadCount ?? this.downloadCount,
      fileCount: fileCount ?? this.fileCount,
      requiresPassword: requiresPassword ?? this.requiresPassword,
      passwordVerified: passwordVerified ?? this.passwordVerified,
      bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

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
    this.fallbackAddresses = const [],
    this.fingerprint,
    this.isTrusted = false,
    this.isOnline = true,
  });

  final String id;
  final String displayName;
  final String platform;
  final String address;
  final int port;
  final DateTime lastSeen;
  final List<String> fallbackAddresses;
  final String? fingerprint;
  final bool isTrusted;
  final bool isOnline;

  DiscoveredPeer copyWith({
    String? displayName,
    String? address,
    int? port,
    List<String>? fallbackAddresses,
    String? fingerprint,
    bool? isTrusted,
    bool? isOnline,
    DateTime? lastSeen,
  }) {
    return DiscoveredPeer(
      id: id,
      displayName: displayName ?? this.displayName,
      platform: platform,
      address: address ?? this.address,
      port: port ?? this.port,
      lastSeen: lastSeen ?? this.lastSeen,
      fallbackAddresses: fallbackAddresses ?? this.fallbackAddresses,
      fingerprint: fingerprint ?? this.fingerprint,
      isTrusted: isTrusted ?? this.isTrusted,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}
