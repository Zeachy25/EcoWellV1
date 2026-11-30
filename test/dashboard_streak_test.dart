import 'package:ecowell/core/utils/format.dart';
import 'package:ecowell/features/dashboard/data/dashboard_repository.dart';
import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/dashboard/presentation/dashboard_screen.dart';
import 'package:ecowell/features/runs/data/run_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DashboardData _dashboardWithVisitToday(DateTime entryTime) =>
    DashboardData.fromJson({
      'streak_count': 1,
      'longest_streak': 1,
      'total_visits': 1,
      'distinct_places': 1,
      'recent': [
        {
          'place_name': 'Test Park',
          'entry_time': entryTime.toIso8601String(),
          'exit_time': entryTime
              .add(const Duration(minutes: 40))
              .toIso8601String(),
          'pre_score': 8,
          'post_score': 4,
          'stress_reduction_score': 4,
        },
      ],
    });

Widget _host(DashboardData data) {
  return ProviderScope(
    overrides: [
      dashboardProvider.overrideWith((ref) async => data),
      runHistoryProvider.overrideWith((ref) async => const []),
    ],
    child: const MaterialApp(home: DashboardScreen()),
  );
}

void main() {
  testWidgets('streak card shows the current week with today\'s exact date', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dash = _dashboardWithVisitToday(today.add(const Duration(hours: 9)));

    await tester.pumpWidget(_host(dash));
    await tester.pumpAndSettle();

    for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
      expect(find.text(day), findsOneWidget, reason: '$day label');
    }
    final monday = today.subtract(Duration(days: now.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    // A day of this week without a visit. Skip the 1st of the month: the
    // streak number on the card is also "1".
    final unvisitedDay = [
      for (var i = 0; i < 7; i++) monday.add(Duration(days: i)),
    ].firstWhere((d) => d != today && d.day != 1);

    expect(find.text('Today · ${formatFullDate(now)}'), findsOneWidget);
    expect(find.text('${unvisitedDay.day}'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsWidgets);

    final label =
        'Week of ${formatShortDate(monday)} to '
        '${formatShortDate(sunday)}. '
        '1 of 7 days visited. Today is ${formatFullDate(now)}.';
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
      ),
      findsOneWidget,
    );
  });
}