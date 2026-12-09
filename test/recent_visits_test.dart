import 'package:ecowell/features/geofence/data/geofence_service.dart';
import 'package:ecowell/features/visit/data/recent_visits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('no pop-up for 30 minutes after a visit closed', () async {
    var now = DateTime(2026, 12, 9, 10);
    final recent = RecentVisits(clock: () => now);

    expect(await recent.quietAt('park'), isFalse);
    await recent.markClosed('park', finished: false);
    expect(await recent.quietAt('park'), isTrue);
    expect(await recent.quietAt('beach'), isFalse);

    now = now.add(const Duration(minutes: 29));
    expect(await recent.quietAt('park'), isTrue);
    now = now.add(const Duration(minutes: 2));
    expect(await recent.quietAt('park'), isFalse);
  });

  test('"Maybe later" also keeps the pop-up away', () async {
    final now = DateTime(2026, 12, 9, 10);
    final recent = RecentVisits(clock: () => now);
    await recent.markLater('park');
    expect(await recent.quietAt('park'), isTrue);
    expect(recent.finishedRecently('park'), isFalse);
  });

  test('only a finished visit hides the Home "Check in" card', () async {
    final now = DateTime(2026, 12, 9, 10);
    final recent = RecentVisits(clock: () => now);
    await recent.markClosed('park', finished: false);
    expect(recent.finishedRecently('park'), isFalse);
    await recent.markClosed('park', finished: true);
    expect(recent.finishedRecently('park'), isTrue);
  });

  test('it is remembered after the app is opened again', () async {
    final now = DateTime(2026, 12, 9, 10);
    await RecentVisits(clock: () => now).markClosed('park', finished: true);

    final later = RecentVisits(
      clock: () => now.add(const Duration(minutes: 5)),
    );
    expect(await later.quietAt('park'), isTrue);
    expect(later.finishedRecently('park'), isTrue);
  });

  test('leaving a place needs more than the GPS error', () {
    expect(GeofenceService.leaveDistance(8), 10);
    expect(GeofenceService.leaveDistance(35), 35);
  });
}
