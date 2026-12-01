import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';

/// Holds an ephemeral or persisted ECDSA self-signed TLS identity for LAN HTTPS.
class LanTlsIdentity {
  LanTlsIdentity._({
    required this.certificatePem,
    required this.privateKeyPem,
    required this.fingerprintSha256,
  });

  final String certificatePem;
  final String privateKeyPem;
  final String fingerprintSha256;

  String get shortFingerprint {
    final upper = fingerprintSha256.substring(0, 8).toUpperCase();
    return '${upper.substring(0, 4)}-${upper.substring(4, 8)}';
  }

  /// Generates a fresh standard ECDSA P-256 X.509 self-signed certificate.
  factory LanTlsIdentity.generate({String commonName = 'FileShare LAN Peer'}) {
    final keyPair = CryptoUtils.generateEcKeyPair();
    final privateKey = keyPair.privateKey as ECPrivateKey;
    final publicKey = keyPair.publicKey as ECPublicKey;

    final dn = {'CN': commonName, 'O': 'FileShare'};
    final csrPem = X509Utils.generateEccCsrPem(dn, privateKey, publicKey);
    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csrPem,
      365,
      sans: ['localhost', 'fileshare.local'],
    );
    final keyPem = CryptoUtils.encodeEcPrivateKeyToPem(privateKey);
    final fingerprint = fingerprintFromPem(certPem);

    return LanTlsIdentity._(
      certificatePem: certPem,
      privateKeyPem: keyPem,
      fingerprintSha256: fingerprint,
    );
  }

  SecurityContext toSecurityContext() {
    final context = SecurityContext();
    context.useCertificateChainBytes(utf8.encode(certificatePem));
    context.usePrivateKeyBytes(utf8.encode(privateKeyPem));
    return context;
  }

  static String fingerprintFromPem(String certPem) {
    final lines = certPem
        .split('\n')
        .map((l) => l.trim())
        .where((l) =>
            l.isNotEmpty &&
            !l.startsWith('-----BEGIN') &&
            !l.startsWith('-----END'))
        .join();
    final der = base64Decode(lines);
    return sha256.convert(der).toString();
  }

  static String fingerprintFromDer(Uint8List derBytes) {
    return sha256.convert(derBytes).toString();
  }
}
