import 'dart:async';

import 'package:ecowell/core/network/timeout_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Never answers, like a request on a dead connection.
class _HangingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      Completer<http.StreamedResponse>().future;
}

void main() {
  group('TimeoutClient.timeoutFor', () {
    Uri url(String path) => Uri.parse('https://x.supabase.co$path');

    test('tables and RPCs use the default limit', () {
      expect(
        TimeoutClient.timeoutFor(url('/rest/v1/rpc/get_dashboard')),
        TimeoutClient.defaultTimeout,
      );
      expect(
        TimeoutClient.timeoutFor(url('/auth/v1/token')),
        TimeoutClient.defaultTimeout,
      );
    });

    test('functions and storage get longer limits', () {
      expect(
        TimeoutClient.timeoutFor(url('/functions/v1/ai')),
        TimeoutClient.functionsTimeout,
      );
      expect(
        TimeoutClient.timeoutFor(url('/storage/v1/object/post-media/a.jpg')),
        TimeoutClient.storageTimeout,
      );
    });
  });

  test('a request that never answers ends in a TimeoutException', () async {
    final client = TimeoutClient(
      inner: _HangingClient(),
      limitFor: (_) => const Duration(milliseconds: 50),
    );
    await expectLater(
      client.get(Uri.parse('https://x.supabase.co/rest/v1/visits')),
      throwsA(isA<TimeoutException>()),
    );
  });
}
