import 'package:ecowell/features/dashboard/data/dashboard_repository.dart';
import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/visit/presentation/streak_popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal dashboard data: no extra visits, so only "today" lights up.
final _emptyDashboard = DashboardData.fromJson(const {
  'streak_count': 1,
  'longest_streak': 1,
  'total_visits': 1,
  'distinct_places': 1,
  'recent': <dynamic>[],
});

Widget _host(int streak) {
  return ProviderScope(
    overrides: [dashboardProvider.overrideWith((ref) async => _emptyDashboard)],
    child: MaterialApp(home: StreakPopup(streakCount: streak)),
  );
}

void main() {
  testWidgets('shows the streak count and day unit', (tester) async {
    await tester.pumpWidget(_host(1));
    // The flame loops forever, so pump a fixed frame instead of settling.
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.text('1'), findsOneWidget);
    expect(find.text('day streak'), findsOneWidget);
    expect(find.text('Nice work!'), findsOneWidget);
    expect(find.text('Mon'), findsOneWidget);
    expect(find.text('Sun'), findsOneWidget);
  });

  testWidgets('a full week switches the unit to weeks', (tester) async {
    await tester.pumpWidget(_host(7));
    await tester.pump(const Duration(milliseconds: 900));

    // 7 days is shown as "1 week streak", with the day count underneath.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('week streak'), findsOneWidget);
    expect(find.text('7 days in a row'), findsOneWidget);
  });

  testWidgets('13 days still counts as 1 week', (tester) async {
    await tester.pumpWidget(_host(13));
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.text('1'), findsOneWidget);
    expect(find.text('13 days in a row'), findsOneWidget);
  });
}
