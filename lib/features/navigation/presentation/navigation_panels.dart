part of 'navigation_screen.dart';

// The instruction banner, review bar, bottom panel and error view of the navigation screen.

class LatLngTween extends Tween<LatLng> {
  LatLngTween({required LatLng begin, required LatLng end})
    : super(begin: begin, end: end);

  @override
  LatLng lerp(double t) => LatLng(
    begin!.latitude + (end!.latitude - begin!.latitude) * t,
    begin!.longitude + (end!.longitude - begin!.longitude) * t,
  );
}

class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({
    required this.icon,
    required this.distanceText,
    required this.instruction,
    required this.rerouting,
  });

  final IconData icon;
  final String distanceText;
  final String instruction;
  final bool rerouting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: scheme.primaryContainer,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 40, color: scheme.onPrimaryContainer),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (distanceText.isNotEmpty)
                    Text(
                      distanceText,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  Text(
                    rerouting ? 'Rerouting...' : instruction,
                    style: textTheme.bodyLarge?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationReviewBar extends StatelessWidget {
  const _DestinationReviewBar({required this.onConfirm});

  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.edit_location, color: scheme.primary),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Drag the pin to the entrance, then confirm.'),
            ),
            TextButton(onPressed: onConfirm, child: const Text('Confirm')),
          ],
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.arrived,
    required this.placeName,
    required this.remainingDistance,
    required this.remainingTime,
    required this.onEnd,
    required this.onStartVisit,
  });

  final bool arrived;
  final String placeName;
  final String remainingDistance;
  final String remainingTime;
  final VoidCallback onEnd;
  final VoidCallback onStartVisit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (arrived) ...[
                Row(
                  children: [
                    Icon(Icons.flag, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You have arrived at $placeName',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text('Start your check-in when you are ready.'),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: onStartVisit,
                  child: const Text('Start check-in'),
                ),
                TextButton(onPressed: onEnd, child: const Text('Not now')),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            remainingTime,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text('$remainingDistance remaining'),
                        ],
                      ),
                    ),
                    OutlinedButton(onPressed: onEnd, child: const Text('End')),
                  ],
                ),
              const SizedBox(height: 8),
              Text(
                'Routes \u00a9 openrouteservice.org | '
                'Map data \u00a9 OpenStreetMap contributors',
                style: textTheme.bodySmall?.copyWith(fontSize: 10),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onClose,
    this.onOpenExternal,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onClose;
  final VoidCallback? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.alt_route,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
            if (onOpenExternal != null)
              TextButton(
                onPressed: onOpenExternal,
                child: const Text('Open in Google Maps'),
              ),
            TextButton(onPressed: onClose, child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}
