import 'dart:convert';
import 'dart:io';

import 'package:client_flutter/core/models/transfer_models.dart';
import 'package:client_flutter/core/services/cloud_api_client.dart';
import 'package:client_flutter/core/utils/file_hasher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseShareInput handles URLs, id:token pairs, and separate tokens', () {
    final fromUrl = parseShareInput(
      'https://share.example.com/t/1111-2222?token=secretTok',
    );
    expect(fromUrl, isNotNull);
    expect(fromUrl!.transferId, '1111-2222');
    expect(fromUrl.token, 'secretTok');

    final fromColon = parseShareInput('abc-123:tok-456');
    expect(fromColon, isNotNull);
    expect(fromColon!.transferId, 'abc-123');
    expect(fromColon.token, 'tok-456');

    final fromSeparate = parseShareInput('abc-123', fallbackToken: 'tok-789');
    expect(fromSeparate, isNotNull);
    expect(fromSeparate!.transferId, 'abc-123');
    expect(fromSeparate.token, 'tok-789');

    expect(looksLikeShortCode('A7K-9M2'), isTrue);
    expect(looksLikeShortCode('a7k9m2'), isTrue);
    expect(looksLikeShortCode('https://example.com/t/1'), isFalse);
  });

  test('CloudApiClient streams upload, verifies SHA-256 download, and rejects tampered hash', () async {
    final tempDir = await Directory.systemTemp.createTemp('fileshare_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    final srcFile = File('${tempDir.path}/sample.txt');
    final sampleBytes = utf8.encode('Streaming upload + SHA-256 download test!');
    await srcFile.writeAsBytes(sampleBytes);
    final expectedSha = await computeFileSha256(srcFile.path);

    var uploadedBytes = <int>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    final baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final path = req.uri.path;
      if (req.method == 'POST' && path == '/api/v1/transfers') {
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'transfer_id': 't-1',
          'sender_label': 'Test Mac',
          'mode': 'cloud',
          'status': 'created',
          'max_downloads': 3,
          'expires_at': DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
          'created_at': DateTime.now().toIso8601String(),
          'sender_token': 'snd-1',
          'recipient_token': 'rec-1',
        }));
      } else if (req.method == 'POST' && path == '/api/v1/transfers/t-1/files') {
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'transfer_id': 't-1',
          'status': 'uploading',
          'expires_in_seconds': 900,
          'files': [
            {
              'file_id': 'f-1',
              'original_name': 'sample.txt',
              'size_bytes': sampleBytes.length,
              'mime_type': 'text/plain',
              'strategy': 'single_put',
              'upload_url': '$baseUrl/s3/put/obj1',
            },
          ],
        }));
      } else if (req.method == 'PUT' && path == '/s3/put/obj1') {
        uploadedBytes = await req.fold<List<int>>([], (a, b) => a..addAll(b));
        req.response.statusCode = 200;
      } else if (req.method == 'POST' && path == '/api/v1/transfers/t-1/complete') {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'transfer_id': 't-1',
          'role': 'sender',
          'sender_label': 'Test Mac',
          'mode': 'cloud',
          'status': 'ready',
          'max_downloads': 3,
          'download_count': 0,
          'expires_at': DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
          'created_at': DateTime.now().toIso8601String(),
          'files': [
            {
              'file_id': 'f-1',
              'original_name': 'sample.txt',
              'size_bytes': sampleBytes.length,
              'mime_type': 'text/plain',
              'sha256': expectedSha,
              'upload_status': 'uploaded',
              'is_risky': false,
            },
          ],
          'events': [],
        }));
      } else if (req.method == 'POST' && path == '/api/v1/transfers/t-1/accept') {
        req.response.statusCode = 200;
        req.response.write(jsonEncode({'transfer_id': 't-1', 'status': 'accepted'}));
      } else if (req.method == 'POST' &&
          path == '/api/v1/transfers/t-1/download-authorizations') {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'transfer_id': 't-1',
          'expires_in_seconds': 900,
          'downloads_remaining': 2,
          'files': [
            {
              'file_id': 'f-1',
              'original_name': 'sample.txt',
              'size_bytes': sampleBytes.length,
              'mime_type': 'text/plain',
              'sha256': expectedSha,
              'is_risky': false,
              'download_url': '$baseUrl/s3/get/obj1',
            },
          ],
        }));
      } else if (req.method == 'GET' && path == '/s3/get/obj1') {
        req.response.statusCode = 200;
        req.response.add(uploadedBytes);
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final client = CloudApiClient(baseUrl: baseUrl);
    final created = await client.createTransfer(senderLabel: 'Test Mac');
    final instructions = await client.registerFiles(
      transferId: created.id,
      senderToken: created.senderToken!,
      files: [
        TransferFileItem(
          id: 'local-1',
          name: 'sample.txt',
          sizeBytes: sampleBytes.length,
          sha256: expectedSha,
          localPath: srcFile.path,
        ),
      ],
    );

    var lastSent = 0;
    await client.uploadFileDirect(
      instruction: instructions.first,
      filePath: srcFile.path,
      contentType: 'text/plain',
      onProgress: (sent) => lastSent = sent,
    );
    expect(lastSent, sampleBytes.length);
    expect(uploadedBytes, sampleBytes);

    await client.completeTransfer(
      transferId: created.id,
      senderToken: created.senderToken!,
      files: [(fileId: 'f-1', sha256: expectedSha, parts: const [])],
    );

    await client.acceptTransfer(
      transferId: created.id,
      recipientToken: created.recipientToken!,
    );
    final dlAuth = await client.authorizeDownloads(
      transferId: created.id,
      recipientToken: created.recipientToken!,
    );

    final destPath = '${tempDir.path}/downloaded.txt';
    final verifiedSha = await client.downloadAndVerifyFile(
      downloadUrl: dlAuth.first.downloadUrl,
      destinationPath: destPath,
      expectedSha256: dlAuth.first.sha256,
      onProgress: (_) {},
    );
    expect(verifiedSha, expectedSha);
    expect(await File(destPath).readAsBytes(), sampleBytes);

    // Tampered expected hash must reject and discard file
    final badDest = '${tempDir.path}/bad.txt';
    await expectLater(
      client.downloadAndVerifyFile(
        downloadUrl: dlAuth.first.downloadUrl,
        destinationPath: badDest,
        expectedSha256: '0' * 64,
        onProgress: (_) {},
      ),
      throwsA(isA<CloudApiException>()),
    );
    expect(await File(badDest).exists(), isFalse);
    expect(await File('$badDest.part').exists(), isFalse);
  });
}
