import 'dart:convert';

import 'package:client_flutter/core/services/cloud_api_client.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('CloudApiClient sends emails and parses Cloud Inbox items cleanly', () async {
    late Map<String, dynamic> capturedCreateBody;

    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/v1/transfers') {
        capturedCreateBody =
            jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'transfer_id': '11111111-2222-3333-4444-555555555555',
            'sender_label': 'MacBook Air',
            'sender_email': 'sender@gmail.com',
            'recipient_email': 'friend@gmail.com',
            'mode': 'cloud',
            'status': 'created',
            'max_downloads': 5,
            'expires_at': '2026-12-06T00:00:00Z',
            'created_at': '2026-12-05T00:00:00Z',
            'sender_token': 'stoken',
            'recipient_token': 'rtoken',
            'share_url': 'http://13.2.0.50:8000/t/11111111-2222-3333-4444-555555555555?token=rtoken',
            'short_code': 'ABC123',
            'requires_password': false,
          }),
          201,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/api/v1/transfers/inbox') {
        expect(request.url.queryParameters['email'], 'friend@gmail.com');
        return http.Response(
          jsonEncode({
            'email': 'friend@gmail.com',
            'transfers': [
              {
                'transfer_id': '11111111-2222-3333-4444-555555555555',
                'sender_label': 'MacBook Air',
                'sender_email': 'sender@gmail.com',
                'recipient_email': 'friend@gmail.com',
                'status': 'ready',
                'file_count': 1,
                'total_bytes': 1024,
                'requires_password': false,
                'recipient_token': 'scoped-claim',
                'expires_at': '2026-12-06T00:00:00Z',
                'created_at': '2026-12-05T00:00:00Z',
                'files': [
                  {
                    'file_id': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                    'original_name': 'report.pdf',
                    'size_bytes': 1024,
                    'mime_type': 'application/pdf',
                    'is_risky': false,
                  }
                ],
              }
            ],
          }),
          200,
        );
      }

      if (request.method == 'GET' &&
          request.url.path ==
              '/api/v1/transfers/11111111-2222-3333-4444-555555555555') {
        return http.Response(
          jsonEncode({
            'transfer_id': '11111111-2222-3333-4444-555555555555',
            'role': 'recipient',
            'sender_label': 'MacBook Air',
            'sender_email': 'sender@gmail.com',
            'recipient_email': 'friend@gmail.com',
            'mode': 'cloud',
            'status': 'ready',
            'max_downloads': 5,
            'download_count': 0,
            'file_count': 1,
            'requires_password': false,
            'password_verified': true,
            'expires_at': '2026-12-06T00:00:00Z',
            'created_at': '2026-12-05T00:00:00Z',
            'files': [
              {
                'file_id': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                'original_name': 'report.pdf',
                'size_bytes': 1024,
                'mime_type': 'application/pdf',
                'sha256': null,
                'upload_status': 'uploaded',
                'is_risky': false,
              }
            ],
            'events': [],
          }),
          200,
        );
      }

      return http.Response('{}', 404);
    });

    final api = CloudApiClient(baseUrl: 'http://localhost:8000', httpClient: client);
    final created = await api.createTransfer(
      senderLabel: 'MacBook Air',
      senderEmail: 'Sender@Gmail.com',
      recipientEmail: 'Friend@Gmail.com',
    );
    expect(capturedCreateBody['sender_email'], 'sender@gmail.com');
    expect(capturedCreateBody['recipient_email'], 'friend@gmail.com');
    expect(created.recipientEmail, 'friend@gmail.com');

    final appState = AppState(cloudClient: api);
    await appState.setUserEmail('Friend@Gmail.com');
    expect(appState.emailInboxTransfers.length, 1);
    expect(appState.emailInboxTransfers.first.files.first.name, 'report.pdf');

    // Scanned share link automatically updates backend origin from localhost -> 13.2.0.50:8000
    final inspected = await appState.inspectIncomingByInput(
      rawInput:
          'http://13.2.0.50:8000/t/11111111-2222-3333-4444-555555555555?token=scoped-claim',
    );
    expect(inspected, isNotNull);
    expect(appState.backendUrl, 'http://13.2.0.50:8000');
  });
}
