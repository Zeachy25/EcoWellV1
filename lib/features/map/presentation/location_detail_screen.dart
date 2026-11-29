import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../data/map_providers.dart';
import '../domain/green_space.dart';
import 'location_details_view.dart';

class LocationDetailScreen extends StatelessWidget {
  const LocationDetailScreen({super.key, required this.space});

  final GreenSpace space;

  @override
  Widget build(BuildContext context) {
    return _LocationScaffold(
      child: OrganicBackgroundCircles(child: LocationDetailsView(space: space)),
    );
  }
}

/// `/location/:id` opened without a place in `extra` (a restored route or a
/// link): finds the place by id in the green spaces list, which also works
/// offline from the cache.
class LocationByIdScreen extends ConsumerWidget {
  const LocationByIdScreen({super.key, required this.placeId});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaces = ref.watch(greenSpacesProvider);
    return spaces.when(
      loading: () => const _LocationScaffold(
        child: Center(child: AppProgressIndicator.section()),
      ),
      error: (_, _) => _LocationScaffold(
        child: _NotFound(
          message: 'Could not load this place. Check your connection.',
          onRetry: () => ref.invalidate(greenSpacesProvider),
        ),
      ),
      data: (list) {
        for (final space in list) {
          if (space.id == placeId) return LocationDetailScreen(space: space);
        }
        return const _LocationScaffold(
          child: _NotFound(message: 'This place is no longer available.'),
        );
      },
    );
  }
}

class _LocationScaffold extends StatelessWidget {
  const _LocationScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.eco.background,
      appBar: AppBar(
        backgroundColor: context.eco.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: context.eco.greenInk,
        title: const Text('Location Details'),
      ),
      body: child,
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (onRetry != null)
              FilledButton(onPressed: onRetry, child: const Text('Try again'))
            else
              FilledButton(
                onPressed: () => context.go('/home'),
                child: const Text('Go to Home'),
              ),
          ],
        ),
      ),
    );
  }
}
