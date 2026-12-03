import 'package:ecowell/features/visit/data/visit_times_store.dart';
import 'package:ecowell/features/visit/domain/visit_timing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 1, 10);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  group('visitPlaceTimes', () {
    test('keeps the arrival before Start and a departure before End', () {
      final t = visitPlaceTimes(
        entry: ago(50),
        end: now,
        arrival: ago(55),
        departure: ago(5),
      );
      expect(t.arrived, ago(55));
      expect(t.departed, ago(5));
    });

    test('nothing from location when the visit was started by hand', () {
      final t = visitPlaceTimes(entry: ago(50), end: now);
      expect(t.arrived, isNull);
      expect(t.departed, isNull);
    });

    test('an arrival just after Start still counts', () {
      expect(
        visitPlaceTimes(entry: ago(50), end: now, arrival: ago(49)).arrived,
        ago(49),
      );
    });

    test('drops both when the user had left before Start', () {
      final t = visitPlaceTimes(
        entry: ago(30),
        end: now,
        arrival: ago(120),
        departure: ago(60),
      );
      expect(t.arrived, isNull);
      expect(t.departed, isNull);
    });

    test('drops an arrival from an earlier day', () {
      expect(
        visitPlaceTimes(
          entry: ago(30),
          end: now,
          arrival: ago(13 * 60),
        ).arrived,
        isNull,
      );
    });
  });

  group('visitEndTime', () {
    test('ends when the user left, not when they tapped End visit', () {
      expect(
        visitEndTime(entry: ago(60), endTapped: now, departure: ago(20)),
        ago(20),
      );
    });

    test('ends at the tap while the user is still there', () {
      expect(visitEndTime(entry: ago(60), endTapped: now), now);
    });

    test('ignores a departure from before this visit', () {
      expect(
        visitEndTime(entry: ago(30), endTapped: now, departure: ago(45)),
        now,
      );
    });

    test('never ends before it starts', () {
      final entry = now.add(const Duration(minutes: 1)); // server clock ahead
      expect(visitEndTime(entry: entry, endTapped: now), entry);
    });
  });

  test('a visit left open for over 12 hours is stale', () {
    expect(isStaleVisit(entry: ago(30), now: now), isFalse);
    expect(isStaleVisit(entry: ago(13 * 60), now: now), isTrue);
  });

  group('VisitTimesStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a new arrival clears the old departure', () async {
      final store = VisitTimesStore();
      await store.recordArrival('park', ago(120));
      await store.recordDeparture('park', ago(60));
      await store.recordArrival('park', ago(5));
      expect(await store.arrival('park'), ago(5));
      expect(await store.departure('park'), isNull);
    });

    test('coming back clears the departure; finishing clears both', () async {
      final store = VisitTimesStore();
      await store.recordArrival('park', ago(30));
      await store.recordDeparture('park', ago(10));
      expect(await store.departure('park'), ago(10));
      await store.clearDeparture('park');
      expect(await store.departure('park'), isNull);
      await store.clear('park');
      expect(await store.arrival('park'), isNull);
    });

    test('remembers the Start tap until the visit closes', () async {
      final store = VisitTimesStore();
      expect(await store.startedAt('visit-1'), isNull);
      await store.markStarted('visit-1', ago(15));
      expect(await store.startedAt('visit-1'), ago(15));
      await store.clearStarted('visit-1');
      expect(await store.startedAt('visit-1'), isNull);
    });

    test(
      'finishing keeps the times for the visit and clears the place',
      () async {
        final store = VisitTimesStore();
        await store.recordArrival('park', ago(70));
        await store.keepPlaceTimes(
          visitId: 'v1',
          placeId: 'park',
          entry: ago(60),
          end: ago(10),
        );
        final kept = await store.placeTimes('v1');
        expect(kept?.arrived, ago(70));
        expect(kept?.departed, isNull);
        expect(await store.arrival('park'), isNull);
      },
    );

    test('leaving after End visit becomes the departure', () async {
      final store = VisitTimesStore();
      await store.recordArrival('park', ago(70));
      await store.keepPlaceTimes(
        visitId: 'v1',
        placeId: 'park',
        entry: ago(60),
        end: ago(10),
      );
      await store.recordLeftAfterVisit('other', ago(8)); // another place
      expect((await store.placeTimes('v1'))?.departed, isNull);
      await store.recordLeftAfterVisit('park', ago(5));
      expect((await store.placeTimes('v1'))?.departed, ago(5));
      await store.recordLeftAfterVisit('park', ago(1)); // first one stays
      expect((await store.placeTimes('v1'))?.departed, ago(5));
    });

    test('kept until the server has the arrival and the departure', () async {
      final store = VisitTimesStore();
      await store.recordArrival('park', ago(70));
      await store.keepPlaceTimes(
        visitId: 'v1',
        placeId: 'park',
        entry: ago(60),
        end: ago(10),
      );
      final first = (await store.pendingPlaceTimes(now: now)).single;
      await store.markSent(first);
      // Sent, but the departure is still watched for.
      expect((await store.pendingPlaceTimes(now: now)).single.sent, isTrue);
      await store.recordLeftAfterVisit('park', ago(5));
      final second = (await store.pendingPlaceTimes(now: now)).single;
      expect(second.sent, isFalse);
      await store.markSent(second);
      expect(await store.pendingPlaceTimes(now: now), isEmpty);
    });

    test('stops watching for a departure after 12 hours', () async {
      final store = VisitTimesStore();
      await store.keepPlaceTimes(
        visitId: 'v1',
        placeId: 'park',
        entry: ago(60),
        end: ago(10),
      );
      final later = now.add(const Duration(hours: 13));
      await store.recordLeftAfterVisit('park', later);
      expect((await store.placeTimes('v1'))?.departed, isNull);
      expect(await store.pendingPlaceTimes(now: later), isEmpty);
    });

    test('sign-out forgets every place', () async {
      final store = VisitTimesStore();
      await store.recordArrival('a', ago(30));
      await store.recordDeparture('b', ago(10));
      await store.keepPlaceTimes(
        visitId: 'v1',
        placeId: 'a',
        entry: ago(20),
        end: ago(5),
      );
      await store.clearAll();
      expect(await store.placeTimes('v1'), isNull);
      expect(await store.arrival('a'), isNull);
      expect(await store.departure('b'), isNull);
    });
  });
}
