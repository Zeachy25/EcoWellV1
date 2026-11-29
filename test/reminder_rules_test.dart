import 'package:ecowell/features/reminders/domain/reminder_rules.dart';
import 'package:flutter_test/flutter_test.dart';

const _on = ReminderSettings();

void main() {
  group('quiet hours', () {
    test('21:00 to 07:00 runs over midnight', () {
      expect(_on.isQuiet(22 * 60), isTrue);
      expect(_on.isQuiet(3 * 60), isTrue);
      expect(_on.isQuiet(7 * 60), isFalse);
      expect(_on.isQuiet(12 * 60), isFalse);
    });

    test('a daytime window works too', () {
      const s = ReminderSettings(
        quietStartMinute: 12 * 60,
        quietEndMinute: 13 * 60,
      );
      expect(s.isQuiet(12 * 60 + 30), isTrue);
      expect(s.isQuiet(14 * 60), isFalse);
    });
  });

  group('daily reminder', () {
    test('7:30 am without any visits', () {
      expect(usualReminderMinute(const [], _on), 7 * 60 + 30);
    });

    test('30 minutes before the usual visit time', () {
      final visits = [
        VisitFact(DateTime(2026, 11, 20, 17, 0), 2),
        VisitFact(DateTime(2026, 11, 21, 17, 30), 1),
        VisitFact(DateTime(2026, 11, 22, 18, 0), 3),
      ];
      expect(usualReminderMinute(visits, _on), 17 * 60); // median 17:30
    });

    test('moved out of the quiet hours', () {
      final late = [VisitFact(DateTime(2026, 11, 20, 22, 0), 2)];
      expect(usualReminderMinute(late, _on), 7 * 60);
    });

    test('off in Settings: not planned', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 28, 9),
        visits: const [],
        streakCount: 0,
        settings: _on.copyWith(daily: false),
      );
      expect(plan.dailyMinute, isNull);
    });
  });

  group('streak reminder', () {
    final yesterday5pm = VisitFact(DateTime(2026, 11, 27, 17, 0), 2);

    test('about 20 hours after yesterday\'s visit', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 28, 9),
        visits: [yesterday5pm],
        streakCount: 4,
        settings: _on,
      );
      expect(plan.streakAt, DateTime(2026, 11, 28, 13));
    });

    test('not when the user already visited today', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 28, 15),
        visits: [yesterday5pm, VisitFact(DateTime(2026, 11, 28, 8), 1)],
        streakCount: 5,
        settings: _on,
      );
      expect(plan.streakAt, isNull);
    });

    test('a time inside the quiet hours moves before them', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 28, 9),
        visits: [VisitFact(DateTime(2026, 11, 27, 6, 0), 2)], // +20 h = 02:00
        streakCount: 2,
        settings: _on,
      );
      expect(plan.streakAt, DateTime(2026, 11, 28, 20, 30));
    });

    test('not once the time has passed, and not without a streak', () {
      expect(
        planReminders(
          now: DateTime(2026, 11, 28, 14),
          visits: [yesterday5pm],
          streakCount: 4,
          settings: _on,
        ).streakAt,
        isNull,
      );
      expect(
        planReminders(
          now: DateTime(2026, 11, 28, 9),
          visits: [yesterday5pm],
          streakCount: 0,
          settings: _on,
        ).streakAt,
        isNull,
      );
    });
  });

  group('follow-up after stress went up', () {
    test('10:00 the next morning', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 27, 20),
        visits: [VisitFact(DateTime(2026, 11, 27, 17), -2)],
        streakCount: 1,
        settings: _on,
      );
      expect(plan.followUpAt, DateTime(2026, 11, 28, 10));
    });

    test('not after a visit that helped', () {
      final plan = planReminders(
        now: DateTime(2026, 11, 27, 20),
        visits: [VisitFact(DateTime(2026, 11, 27, 17), 3)],
        streakCount: 1,
        settings: _on,
      );
      expect(plan.followUpAt, isNull);
    });
  });
}
