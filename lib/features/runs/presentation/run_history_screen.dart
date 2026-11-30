import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../data/run_repository.dart';
import 'run_list_tile.dart';

/// Every Quick Run saved on this phone (including ones still waiting to
/// sync). Reads the local database, so it opens offline.
class RunHistoryScreen extends ConsumerWidget {
  const RunHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(runHistoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Quick Run history')),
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
          logDebug('Run history error: $e');
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Could not open your runs. Please try again.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
        data: (runs) {
          if (runs.isEmpty) {
            return const Center(child: _NoRunsCard());
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: runs.length,
            itemBuilder: (context, i) {
              final run = runs[i];
              return RunListTile(
                record: run,
                onTap: () => context.push('/runs/detail', extra: run),
              );
            },
          );
        },
      ),
    );
  }
}

class _NoRunsCard extends StatelessWidget {
  const _NoRunsCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(Icons.directions_run, color: scheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No runs yet. Record a walk or run with Quick Run and it '
                'will show up here - even without a connection.',
                style: textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
