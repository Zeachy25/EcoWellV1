import 'dart:convert';

import 'package:ecowell/core/offline/json_cache.dart';
import 'package:ecowell/features/home/data/name_clip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An empty cache: no clip was ever saved, so NameClip calls the function.
class _EmptyCache implements JsonCache {
  @override
  Future<Object?> read(String key) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A NameClip whose greeting-clip function answers with [respond].
(NameClip, List<http.Request>) _clip(
  http.Response Function(http.Request req) respond,
) {
  final requests = <http.Request>[];
  final client = SupabaseClient(
    'https://test.supabase.co',
    'publishable-test-key',
    httpClient: MockClient((req) async {
      requests.add(req);
      final r = respond(req);
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: req,
      );
    }),
  );
  return (NameClip(client, _EmptyCache()), requests);
}

http.Response _jsonError(int status, String code) => http.Response(
  jsonEncode({'code': code, 'error': code}),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('sends only the first name to greeting-clip', () async {
    final (clip, requests) = _clip((_) => _jsonError(503, 'not_configured'));
    await clip.ensure('uid-1', '  Reyan   Olivar ');
    expect(requests, hasLength(1));
    expect(requests.single.url.path, endsWith('/functions/v1/greeting-clip'));
    expect(jsonDecode(requests.single.body), {'name': 'Reyan'});
  });

  test('missing secrets (503) report failure instead of hiding it', () async {
    final (clip, _) = _clip((_) => _jsonError(503, 'not_configured'));
    expect(await clip.ensure('uid-1', 'Reyan'), isFalse);
  });

  test('a rejected name (400) reports failure', () async {
    final (clip, _) = _clip((_) => _jsonError(400, 'invalid_name'));
    expect(await clip.ensure('uid-1', 'Reyan'), isFalse);
  });

  test('a 200 answer that is not audio reports failure', () async {
    final (clip, _) = _clip(
      (_) => http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(await clip.ensure('uid-1', 'Reyan'), isFalse);
  });

  test('no name or no user: nothing is requested', () async {
    final (clip, requests) = _clip((_) => _jsonError(500, 'unexpected'));
    expect(await clip.ensure('uid-1', '   '), isFalse);
    expect(await clip.ensure('', 'Reyan'), isFalse);
    expect(requests, isEmpty);
  });

  test('two calls at once share one request', () async {
    final (clip, requests) = _clip((_) => _jsonError(503, 'not_configured'));
    await Future.wait([
      clip.ensure('uid-1', 'Reyan'),
      clip.ensure('uid-1', 'Reyan Olivar'),
    ]);
    expect(requests, hasLength(1));
  });
}
