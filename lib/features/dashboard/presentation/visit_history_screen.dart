import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../data/dashboard_repository.dart';
import 'dashboard_screen.dart';

/// Every finished visit, newest first ("See all" under Recent visits).
/// Uses the same data as the dashboard, so it also opens offline from the
/// last synced copy.
class VisitHistoryScreen extends ConsumerWidget {
  const VisitHistoryScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(dashboardProvider);
    try {
      await ref.read(dashboardProvider.future);
    } catch (_) {
      // The error state is shown by the screen itself.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dashboardProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Visit history')),
      body: async.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              ListTileSkeleton(),
              ListTileSkeleton(),
              ListTileSkeleton(),
              ListTileSkeleton(),
            ],
          ),
        ),
        error: (e, _) {
          logDebug('Visit history error: $e');
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Could not open your visits. Please try again.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
        data: (data) {
          final visits = [...data.recent]
            ..sort((a, b) => b.entryTime.compareTo(a.entryTime));
          if (visits.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No visits yet. Your first finished visit will appear here.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: visits.length,
              itemBuilder: (context, i) => VisitTile(visit: visits[i]),
            ),
          );
        },
      ),
    );
  }
}