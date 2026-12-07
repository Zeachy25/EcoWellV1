part of 'home_screen.dart';

// Small shared Home pieces: the offline banner and loading placeholders.

// ───────────────── Offline and loading helpers ─────────────────

class _OfflineBanner extends StatelessWidget {
  final VoidCallback onRetry;
  const _OfflineBanner({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          const Icon(Icons.wifi_off, color: Color(0xFFFF9A5A)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'No connection. Some content could not be loaded.',
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 12.5),
                color: g.text,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: g.accent),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Soft placeholder block shown where data is still loading.
class _LoadingBar extends StatelessWidget {
  final double height;
  const _LoadingBar({required this.height});

  @override
  Widget build(BuildContext context) {
    return Skeleton(height: height, borderRadius: BorderRadius.circular(16));
  }
}

/// Two placeholder place cards, shown while places load.
class _PlaceSkeleton extends StatelessWidget {
  const _PlaceSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const PlaceCardSkeleton(),
        SizedBox(height: Responsive.size(context, 14)),
        const PlaceCardSkeleton(),
      ],
    );
  }
}

// ───────────────── Places (real green spaces + search) ─────────────────
