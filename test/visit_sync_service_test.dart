import 'dart:convert';

import 'package:ecowell/features/visit/data/offline_visit_store.dart';
import 'package:ecowell/features/visit/data/visit_sync_service.dart';
import 'package:ecowell/features/visit/data/visit_times_store.dart';
import 'package:ecowell/features/visit/domain/queued_visit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The phone's queue, in memory. Only what VisitSyncService calls.
class _FakeStore implements OfflineVisitStore {
  final attached = <String, String>{};
  final removed = <String>[];
  bool failAttach = false;

  /// Visits still waiting on the phone.
  final queued = <String>{};

  @override
  Future<QueuedVisit?> find(String id) async =>
      queued.contains(id) ? _visit(id: id) : null;

  @override
  Future<void> attachServerId(String id, String serverVisitId) async {
    if (failAttach) throw StateError('app killed before the id was saved');
    attached[id] = serverVisitId;
  }

  @override
  Future<void> remove(String id) async => removed.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records the Supabase requests and answers like PostgREST would.
class _Server {
  final requests = <http.Request>[];
  final visitIds = <String>{};
  bool assessmentExists = false;

  /// A server where supabase/visit_times.sql has not been run yet.
  bool oldFinishVisit = false;

  /// A server without visits.arrived_at / departed_at.
  bool noPlaceTimeColumns = false;

  late final client = SupabaseClient(
    'https://test.supabase.co',
    'publishable-test-key',
    httpClient: _mock((req) async {
      requests.add(req);
      final path = req.url.path;
      if (path.endsWith('/visits') && req.method == 'POST') {
        final row = jsonDecode(req.body) as Map<String, dynamic>;
        visitIds.add(row['id'] as String); // ON CONFLICT (id) DO NOTHING
        return http.Response('', 201);
      }
      if (path.endsWith('/visits') && req.method == 'PATCH') {
        if (noPlaceTimeColumns && req.body.contains('arrived_at')) {
          return http.Response(
            jsonEncode({'code': 'PGRST204', 'message': 'no column'}),
            400,
          );
        }
        return http.Response('', 204);
      }
      if (path.endsWith('/assessments')) {
        if (assessmentExists) {
          return http.Response(
            jsonEncode({'code': '23505', 'message': 'duplicate key'}),
            409,
          );
        }
        assessmentExists = true;
        return http.Response('', 201);
      }
      if (path.endsWith('/rpc/finish_visit')) {
        final params = jsonDecode(req.body) as Map<String, dynamic>;
        if (oldFinishVisit && params.containsKey('p_exit_time')) {
          return http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'not found'}),
            404,
          );
        }
        return http.Response(
          jsonEncode({
            'pre_score': 10,
            'post_score': 6,
            'stress_reduction_score': 4,
            'streak_count': 3,
            'longest_streak': 5,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('unexpected ${req.method} $path', 500);
    }),
  );

  Iterable<http.Request> to(String suffix) =>
      requests.where((r) => r.url.path.endsWith(suffix));
}

/// A fake HTTP client whose responses carry their request, as real ones do
/// (PostgREST reads it).
MockClient _mock(Future<http.Response> Function(http.Request req) handler) =>
    MockClient((req) async {
      final r = await handler(req);
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: req,
      );
    });

const _uuid = '3f2b8c1e-9a4d-4e7f-b2c6-0d1e2f3a4b5c';

QueuedVisit _visit({
  String id = _uuid,
  QueuedVisitStatus status = QueuedVisitStatus.pendingSync,
  String? serverVisitId,
  DateTime? exitTime,
}) => QueuedVisit(
  id: id,
  userId: 'user-1',
  placeId: 'place-1',
  placeName: 'Park',
  entryTime: DateTime.utc(2026, 11, 28, 1),
  status: status,
  serverVisitId: serverVisitId,
  preAnswers: const [3, 2, 3, 2],
  postAnswers: const [1, 2, 1, 2],
  quietRating: 4,
  exitTime: exitTime,
);

void main() {
  late _Server server;
  late _FakeStore store;
  late VisitSyncService sync;

  setUp(() {
    server = _Server();
    store = _FakeStore();
    sync = VisitSyncService(client: server.client, store: store);
  });

  test('a finished visit is created, assessed, closed and removed', () async {
    final result = await sync.syncVisit(_visit());

    expect(result?.stressReductionScore, 4);
    final insert = server.to('/visits').single;
    expect(insert.url.queryParameters['on_conflict'], 'id');
    expect(jsonDecode(insert.body)['id'], _uuid);
    expect(server.to('/assessments'), hasLength(1));
    expect(server.to('/rpc/finish_visit'), hasLength(1));
    expect(store.attached[_uuid], _uuid);
    expect(store.removed, [_uuid]);
  });

  test('the finish sends when the visit really began and ended', () async {
    final left = DateTime.utc(2026, 11, 28, 1, 45);
    await sync.syncVisit(_visit(exitTime: left));

    final params =
        jsonDecode(server.to('/rpc/finish_visit').single.body)
            as Map<String, dynamic>;
    expect(DateTime.parse(params['p_exit_time'] as String), left);
    expect(
      DateTime.parse(params['p_entry_time'] as String),
      DateTime.utc(2026, 11, 28, 1),
    );
  });

  test('an older server: closes the old way, then fixes the times', () async {
    server.oldFinishVisit = true;
    final left = DateTime.utc(2026, 11, 28, 1, 45);
    final result = await sync.syncVisit(_visit(exitTime: left));

    expect(result?.stressReductionScore, 4);
    final calls = server.to('/rpc/finish_visit').toList();
    expect(calls, hasLength(2));
    expect(jsonDecode(calls.last.body), isNot(contains('p_exit_time')));
    final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
    final body = jsonDecode(patch.body) as Map<String, dynamic>;
    expect(DateTime.parse(body['exit_time'] as String), left);
    expect(patch.url.queryParameters['id'], 'eq.$_uuid');
    expect(store.removed, [_uuid]);
  });

  test(
    'a crash between insert and saving the id creates no second visit',
    () async {
      store.failAttach = true;
      await expectLater(sync.syncVisit(_visit()), throwsStateError);
      expect(server.visitIds, {_uuid});

      store.failAttach = false;
      await sync.syncVisit(_visit());

      // Both attempts sent the same id, so the server still has one row.
      expect(server.to('/visits'), hasLength(2));
      expect(server.visitIds, {_uuid});
      expect(store.removed, [_uuid]);
    },
  );

  test(
    'an assessment that already exists (23505) counts as uploaded',
    () async {
      server.assessmentExists = true;
      final result = await sync.syncVisit(_visit(serverVisitId: _uuid));
      expect(result, isNotNull);
      expect(server.to('/visits'), isEmpty, reason: 'row already on server');
      expect(store.removed, [_uuid]);
    },
  );

  test('a visit still in progress is mirrored but stays queued', () async {
    final result = await sync.syncVisit(
      _visit(status: QueuedVisitStatus.inProgress),
    );
    expect(result, isNull);
    expect(server.to('/rpc/finish_visit'), isEmpty);
    expect(store.removed, isEmpty);
  });

  test('a visit queued by an older app version gets a server id', () async {
    // "local-..." ids are not UUIDs, so the server must choose the id.
    final legacy = _Server();
    final legacyClient = SupabaseClient(
      'https://test.supabase.co',
      'publishable-test-key',
      httpClient: _mock((req) async {
        legacy.requests.add(req);
        if (req.url.path.endsWith('/visits')) {
          return http.Response(
            jsonEncode({'id': 'server-id'}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('', 201);
      }),
    );
    final s = VisitSyncService(client: legacyClient, store: store);
    await s.syncVisit(
      _visit(id: 'local-1', status: QueuedVisitStatus.inProgress),
    );
    final insert = legacy.to('/visits').single;
    expect(jsonDecode(insert.body), isNot(contains('id')));
    expect(store.attached['local-1'], 'server-id');
  });

  group('arrival and departure', () {
    final arrived = DateTime.utc(2026, 11, 28, 0, 55);
    final left = DateTime.utc(2026, 11, 28, 2, 10);
    late VisitTimesStore times;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      times = VisitTimesStore();
      await times.recordArrival('place-1', arrived);
      await times.keepPlaceTimes(
        visitId: _uuid,
        placeId: 'place-1',
        entry: DateTime.utc(2026, 11, 28, 1),
        end: DateTime.utc(2026, 11, 28, 2),
      );
      await times.recordLeftAfterVisit('place-1', left);
      sync = VisitSyncService(
        client: server.client,
        store: store,
        times: times,
      );
    });

    test('are saved on the visit, then forgotten on the phone', () async {
      await sync.sendPlaceTimes();
      final patch = server.requests.single;
      expect(patch.method, 'PATCH');
      expect(patch.url.queryParameters['id'], 'eq.$_uuid');
      final body = jsonDecode(patch.body) as Map<String, dynamic>;
      expect(DateTime.parse(body['arrived_at'] as String), arrived);
      expect(DateTime.parse(body['departed_at'] as String), left);
      expect(await times.pendingPlaceTimes(), isEmpty);
    });

    test('wait while the visit itself is still on the phone', () async {
      store.queued.add(_uuid);
      await sync.sendPlaceTimes();
      expect(server.requests, isEmpty);
      expect(await times.placeTimes(_uuid), isNotNull);
    });

    test('stay on the phone when the server has no such columns', () async {
      server.noPlaceTimeColumns = true;
      await sync.sendPlaceTimes();
      expect((await times.placeTimes(_uuid))?.sent, isFalse);
    });
  });
}
