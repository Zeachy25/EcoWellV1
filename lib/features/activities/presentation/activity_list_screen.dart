import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../data/activity_repository.dart';
import '../domain/activity_models.dart';
import 'activity_support.dart';
import 'animated_lungs_icon.dart';

/// Lists the activities of one type ("breathing" or "grounding").
class ActivityListScreen extends ConsumerWidget {
  const ActivityListScreen({
    super.key,
    required this.type,
    this.reportResultToCaller = false,
  });

  final String type;
  final bool reportResultToCaller;

  String get _title {
    switch (type) {
      case 'grounding':
        return 'Grounding exercises';
      default:
        return 'Breathing exercises';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(activitiesByTypeProvider(type));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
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
          logDebug('Activities error: $e');
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off, size: 64),
                  const SizedBox(height: 16),
                  const Text(
                    'Could not load the exercises. '
                    'Check your connection and try again.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(activitiesByTypeProvider(type)),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        },
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('No exercises yet.'));
          }
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            itemCount: items.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                  child: Text(
                    type == 'grounding'
                        ? 'Pick one to come back to the present.'
                        : 'Pick one. Voice guidance and animated lungs will lead you.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                );
              }
              final a = items[i - 1];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final completed = await context.push<bool>(
                      '/activity',
                      extra: a,
                    );
                    if (reportResultToCaller && context.mounted) {
                      context.pop(
                        completed == true
                            ? ActivityRunOutcome.completed
                            : ActivityRunOutcome.exitedEarly,
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        a.type == 'breathing'
                            ? const AnimatedLungsIcon(size: 52)
                            : CircleAvatar(
                                radius: 26,
                                backgroundColor: scheme.primaryContainer,
                                child: Icon(
                                  activityIcon(a),
                                  color: scheme.primary,
                                ),
                              ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a.title,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(a.description),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    Icons.timer_outlined,
                                    size: 14,
                                    color: scheme.outline,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    a.durationText,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
