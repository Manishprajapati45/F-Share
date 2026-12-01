import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// Computes SHA-256 over a byte stream without buffering the full payload in RAM.
Future<String> computeStreamSha256(Stream<List<int>> stream) async {
  final output = _DigestSink();
  final input = sha256.startChunkedConversion(output);
  await for (final chunk in stream) {
    input.add(chunk);
  }
  input.close();
  final digest = output.value;
  if (digest == null) {
    throw StateError('Failed to compute SHA-256 digest.');
  }
  return digest.toString();
}

/// Computes lowercase hex SHA-256 of a local file by streaming chunks from disk.
Future<String> computeFileSha256(String path) {
  return computeStreamSha256(File(path).openRead());
}

/// Parses a `fileshare://` or `https://.../t/{id}?token={token}` share URI.
({String transferId, String token})? parseShareInput(
  String rawInput, {
  String? fallbackToken,
}) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return null;

  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.pathSegments.isNotEmpty) {
    final token = uri.queryParameters['token'] ?? fallbackToken ?? '';
    final id = uri.pathSegments.lastWhere(
      (seg) => seg.isNotEmpty,
      orElse: () => '',
    );
    if (id.isNotEmpty && token.isNotEmpty) {
      return (transferId: id, token: token);
    }
  }

  if (fallbackToken != null && fallbackToken.trim().isNotEmpty) {
    return (transferId: trimmed, token: fallbackToken.trim());
  }

  // Allow pasting "<transferId>:<token>" or "<transferId> <token>"
  final parts = trimmed.split(RegExp(r'[:\s]+'));
  if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
    return (transferId: parts[0], token: parts[1]);
  }
  return null;
}

String encodeBase64Utf8(String value) => base64Url.encode(utf8.encode(value));

/// Returns true when user input looks like a 6-8 character short transfer code (e.g. A7K-9M2).
bool looksLikeShortCode(String rawInput) {
  final cleaned = rawInput.replaceAll('-', '').replaceAll(' ', '').trim();
  return RegExp(r'^[A-Za-z0-9]{6,8}$').hasMatch(cleaned);
}
