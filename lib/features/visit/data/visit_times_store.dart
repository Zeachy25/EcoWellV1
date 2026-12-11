import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/visit_timing.dart';

/// When the user arrived at and left the place of one finished visit,
/// waiting on the phone until the server has them.
class PlaceTimes {
  const PlaceTimes({
    required this.visitId,
    required this.placeId,
    required this.finished,
    this.arrived,
    this.departed,
    this.sent = false,
  });

  final String visitId;
  final String placeId;

  /// When End visit was tapped: a departure is watched for until
  /// [visitMaxAge] after it.
  final DateTime finished;
  final DateTime? arrived;
  final DateTime? departed;

  /// True when the server has the times as they are now.
  final bool sent;

  bool get isEmpty => arrived == null && departed == null;

  PlaceTimes copyWith({DateTime? departed, bool? sent}) => PlaceTimes(
    visitId: visitId,
    placeId: placeId,
    finished: finished,
    arrived: arrived,
    departed: departed ?? this.departed,
    sent: sent ?? this.sent,
  );

  Map<String, dynamic> toJson() => {
    'visit': visitId,
    'place': placeId,
    'finished': finished.millisecondsSinceEpoch,
    'arrived': arrived?.millisecondsSinceEpoch,
    'departed': departed?.millisecondsSinceEpoch,
    'sent': sent,
  };

  static PlaceTimes? fromJson(Object? j) {
    if (j is! Map) return null;
    DateTime? time(Object? ms) =>
        ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    final finished = time(j['finished']);
    final visitId = j['visit'];
    final placeId = j['place'];
    if (finished == null || visitId is! String || placeId is! String) {
      return null;
    }
    return PlaceTimes(
      visitId: visitId,
      placeId: placeId,
      finished: finished,
      arrived: time(j['arrived']),
      departed: time(j['departed']),
      sent: j['sent'] == true,
    );
  }
}

/// Remembers, per green space, when the geofence saw the user arrive and
/// leave, even when the app was in the background or restarted in between.
/// When a visit is finished, the times that belong to it move to a
/// [PlaceTimes] entry for that visit (see [keepPlaceTimes]) until they are
/// saved on the server.
///
/// Kept in shared preferences: removed when the visit is finished or
/// cancelled, once the server has them, and on sign-out.
class VisitTimesStore {
  VisitTimesStore({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefs;

  static const _prefix = 'visit_time:';
  static String _arrivalKey(String placeId) => '${_prefix}arrival:$placeId';
  static String _departureKey(String placeId) => '${_prefix}departure:$placeId';
  static String _startedKey(String visitId) => '${_prefix}started:$visitId';
  static const _placeTimesPrefix = '${_prefix}place_times:';

  /// Entries the server never accepted are dropped after this long.
  static const _keepUnsent = Duration(days: 7);

  /// The user tapped Start on this visit. Remembered so a visit reopened
  /// later continues its clock, while one that was never started shows the
  /// Start screen again.
  Future<void> markStarted(String visitId, DateTime time) async {
    final prefs = await _prefs();
    await prefs.setInt(_startedKey(visitId), time.millisecondsSinceEpoch);
  }

  Future<DateTime?> startedAt(String visitId) async =>
      _read(await _prefs(), _startedKey(visitId));

  Future<void> clearStarted(String visitId) async {
    final prefs = await _prefs();
    await prefs.remove(_startedKey(visitId));
  }

  /// A new arrival: any earlier departure belongs to an older stay.
  Future<void> recordArrival(String placeId, DateTime time) async {
    final prefs = await _prefs();
    await prefs.setInt(_arrivalKey(placeId), time.millisecondsSinceEpoch);
    await prefs.remove(_departureKey(placeId));
  }

  Future<void> recordDeparture(String placeId, DateTime time) async {
    final prefs = await _prefs();
    await prefs.setInt(_departureKey(placeId), time.millisecondsSinceEpoch);
  }

  /// The user came back inside: the departure no longer counts.
  Future<void> clearDeparture(String placeId) async {
    final prefs = await _prefs();
    await prefs.remove(_departureKey(placeId));
  }

  Future<DateTime?> arrival(String placeId) async =>
      _read(await _prefs(), _arrivalKey(placeId));

  Future<DateTime?> departure(String placeId) async =>
      _read(await _prefs(), _departureKey(placeId));

  /// The visit at [placeId] was finished or cancelled.
  Future<void> clear(String placeId) async {
    final prefs = await _prefs();
    await prefs.remove(_arrivalKey(placeId));
    await prefs.remove(_departureKey(placeId));
  }

  /// The visit [visitId] at [placeId] ran from [entry] (Start) to [end]
  /// (End visit): keeps the arrival and departure that belong to it (see
  /// `visitPlaceTimes`), then forgets the place's times.
  Future<void> keepPlaceTimes({
    required String visitId,
    required String placeId,
    required DateTime entry,
    required DateTime end,
  }) async {
    final t = visitPlaceTimes(
      entry: entry,
      end: end,
      arrival: await arrival(placeId),
      departure: await departure(placeId),
    );
    await _putPlaceTimes(
      PlaceTimes(
        visitId: visitId,
        placeId: placeId,
        finished: end,
        arrived: t.arrived,
        departed: t.departed,
      ),
    );
    await clear(placeId);
  }

  /// The user left [placeId] at [time]: the departure of each visit there
  /// that was finished in the last [visitMaxAge] and has none yet.
  Future<void> recordLeftAfterVisit(String placeId, DateTime time) async {
    for (final p in await pendingPlaceTimes()) {
      if (p.placeId != placeId || p.departed != null) continue;
      if (time.isBefore(p.finished)) continue;
      if (time.difference(p.finished) > visitMaxAge) continue;
      await _putPlaceTimes(p.copyWith(departed: time, sent: false));
    }
  }

  /// Every visit's kept times, dropping ones that are no longer needed.
  Future<List<PlaceTimes>> pendingPlaceTimes({DateTime? now}) async {
    final prefs = await _prefs();
    final at = now ?? DateTime.now();
    final out = <PlaceTimes>[];
    for (final key in prefs.getKeys().where(
      (k) => k.startsWith(_placeTimesPrefix),
    )) {
      final p = _decode(prefs.getString(key));
      final bool done;
      if (p == null) {
        done = true;
      } else {
        final age = at.difference(p.finished);
        done = !p.sent && !p.isEmpty
            // Not on the server yet: retried for a week.
            ? age > _keepUnsent
            // On the server (or nothing to send): kept only while a
            // departure is still watched for.
            : p.departed != null || age > visitMaxAge;
      }
      if (done || p == null) {
        await prefs.remove(key);
      } else {
        out.add(p);
      }
    }
    return out;
  }

  /// The kept times of one visit, or null.
  Future<PlaceTimes?> placeTimes(String visitId) async =>
      _decode((await _prefs()).getString('$_placeTimesPrefix$visitId'));

  /// The server saved [sent]'s times.
  Future<void> markSent(PlaceTimes sent) async {
    final current = await placeTimes(sent.visitId);
    // A departure that came in meanwhile still has to be sent.
    if (current == null || current.departed != sent.departed) return;
    await _putPlaceTimes(current.copyWith(sent: true));
  }

  Future<void> _putPlaceTimes(PlaceTimes p) async {
    final prefs = await _prefs();
    await prefs.setString(
      '$_placeTimesPrefix${p.visitId}',
      jsonEncode(p.toJson()),
    );
  }

  static PlaceTimes? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return PlaceTimes.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Sign-out: forget every place.
  Future<void> clearAll() async {
    final prefs = await _prefs();
    for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
      await prefs.remove(key);
    }
  }

  static DateTime? _read(SharedPreferences prefs, String key) {
    final ms = prefs.getInt(key);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }
}

final visitTimesStoreProvider = Provider<VisitTimesStore>(
  (ref) => VisitTimesStore(),
);
