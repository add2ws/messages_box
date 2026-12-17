import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:messages_box/services/api_client.dart';

void main() {
  test('checkHealth sends request and parses ok flag', () async {
    final client = ApiClient(
      httpClient: MockClient((request) async {
        expect(request.url.toString(), 'https://api.example.com/health');
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    expect(await client.checkHealth('https://api.example.com/'), isTrue);
  });

  test('fetchMessages attaches Bearer token and parses metadata items', () async {
    final client = ApiClient(
      httpClient: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer my-secret-token');
        expect(request.url.path, '/api/messages');
        expect(request.url.queryParameters['since'], '1000');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'msg-1',
                'title': 'Daily Report',
                'summary': 'All systems nominal',
                'sentAt': 1700000000000,
              }
            ]
          }),
          200,
        );
      }),
    );

    final items = await client.fetchMessages(
      baseUrl: 'https://api.example.com',
      apiToken: 'my-secret-token',
      sinceMs: 1000,
    );
    expect(items, hasLength(1));
    expect(items.first.id, 'msg-1');
    expect(items.first.title, 'Daily Report');
    expect(items.first.body, isNull);
  });

  test('fetchMessageDetail throws typed ApiException for 401 and 404', () async {
    final client = ApiClient(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/unauth')) {
          return http.Response('{"error":"Unauthorized"}', 401);
        }
        if (request.url.path.endsWith('/missing')) {
          return http.Response('{"error":"Not Found"}', 404);
        }
        return http.Response(
          jsonEncode({
            'id': 'ok-1',
            'title': 'Title',
            'summary': 'Summary',
            'body': '# Body',
            'sentAt': 1700000000000,
          }),
          200,
        );
      }),
    );

    await expectLater(
      client.fetchMessageDetail(baseUrl: 'https://api.example.com', id: 'unauth'),
      throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
    );

    await expectLater(
      client.fetchMessageDetail(baseUrl: 'https://api.example.com', id: 'missing'),
      throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.notFound)),
    );

    final detail = await client.fetchMessageDetail(baseUrl: 'https://api.example.com', id: 'ok-1');
    expect(detail.body, '# Body');
  });
}
