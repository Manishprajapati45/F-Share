import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/transfer_engine.dart';
import 'package:client_flutter/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatBytes', () {
    test('formats bytes, KB, MB, GB cleanly', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.00 KB');
      expect(formatBytes(1048576), '1.00 MB');
      expect(formatBytes(1073741824), '1.00 GB');
    });
  });

  group('isRiskyFileName', () {
    test('flags executable and installer extensions', () {
      expect(isRiskyFileName('installer.dmg'), isTrue);
      expect(isRiskyFileName('setup.EXE'), isTrue);
      expect(isRiskyFileName('payload.sh'), isTrue);
      expect(isRiskyFileName('app.apk'), isTrue);
    });

    test('allows normal document and media extensions', () {
      expect(isRiskyFileName('report.pdf'), isFalse);
      expect(isRiskyFileName('photo.jpg'), isFalse);
      expect(isRiskyFileName('archive.zip'), isFalse);
    });
  });

  group('sanitizeFileName', () {
    test('strips directory traversal and control characters', () {
      expect(sanitizeFileName('../../etc/passwd'), 'passwd');
      expect(sanitizeFileName(r'C:\Users\alice\notes.txt'), 'notes.txt');
      expect(sanitizeFileName('..'), 'unnamed_file');
      expect(sanitizeFileName(''), 'unnamed_file');
    });
  });

  group('recommendTransferMode', () {
    test('never silently switches away from explicit local preference', () {
      expect(
        recommendTransferMode(
          userPreference: TransferMode.local,
          peerReachableOnLan: false,
          cloudAvailable: true,
        ),
        TransferMode.local,
      );
    });

    test('prefers local when hybrid and peer is on LAN', () {
      expect(
        recommendTransferMode(
          userPreference: TransferMode.hybrid,
          peerReachableOnLan: true,
          cloudAvailable: true,
        ),
        TransferMode.local,
      );
    });
  });
}
