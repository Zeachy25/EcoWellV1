part of 'navigation_screen.dart';

// The parts of the directions screen (Option B, EcoWell green): turn banner,
// preview card, progress card, arrival card, steps sheet, review bar, errors.

class LatLngTween extends Tween<LatLng> {
  LatLngTween({required LatLng begin, required LatLng end})
    : super(begin: begin, end: end);

  @override
  LatLng lerp(double t) => LatLng(
    begin!.latitude + (end!.latitude - begin!.latitude) * t,
    begin!.longitude + (end!.longitude - begin!.longitude) * t,
  );
}

/// Maneuver codes (see `maneuverType` in google_routes_service.dart)
/// -> icons.
IconData maneuverIcon(int type) => switch (type) {
  0 => Icons.turn_left,
  1 => Icons.turn_right,
  2 => Icons.turn_sharp_left,
  3 => Icons.turn_sharp_right,
  4 => Icons.turn_slight_left,
  5 => Icons.turn_slight_right,
  7 || 8 => Icons.roundabout_left,
  9 => Icons.u_turn_left,
  10 => Icons.flag,
  11 => Icons.navigation,
  12 => Icons.fork_left,
  13 => Icons.fork_right,
  _ => Icons.straight,
};

const _forest = Color(0xFF143D2B);
const _amber = Color(0xFFB45309);

/// Debug builds only: the numbers behind the dot, to read off on a test
/// walk ("acc 12 m · phone 0.6 · filt 0.2 m/s · still · on route 4 m").
class _GpsDebugReadout extends StatelessWidget {
  const _GpsDebugReadout({
    required this.dot,
    required this.still,
    required this.accelRms,
  });
  final RouteDot dot;
  final bool? still;
  final double? accelRms;

  @override
  Widget build(BuildContext context) {
    final lines = [
      'accel ${accelRms?.toStringAsFixed(2) ?? '-'} m/s² · '
          '${switch (still) {
            true => 'phone STILL',
            false => 'phone walking',
            null => 'no sensor',
          }}',
      'acc ${dot.accuracy.toStringAsFixed(0)} m · '
          'phone ${dot.reportedSpeed.toStringAsFixed(1)} · '
          'filt ${dot.filteredSpeed.toStringAsFixed(1)} m/s',
      '${dot.moving ? 'MOVING' : 'resting'} · '
          'dot ${dot.speed.toStringAsFixed(1)} m/s · '
          '${dot.predict ? 'started' : 'preview'}',
      '${dot.onRoute ? 'on route' : 'OFF route'} '
          '${dot.offRouteMeters.toStringAsFixed(0)} m'
          '${dot.onLine ? ' · on line' : ''} · '
          'circle ${dot.drawnAccuracy.toStringAsFixed(0)} m',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        lines.join('\n'),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontFamily: 'monospace',
          height: 1.3,
        ),
      ),
    );
  }
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: context.eco.surface,
  borderRadius: BorderRadius.circular(24),
  border: context.isDarkMode ? Border.all(color: context.eco.cardBorder) : null,
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.18),
      blurRadius: 22,
      offset: const Offset(0, 8),
    ),
  ],
);

/// White round map button (back, recenter).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.accent = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.eco.surface,
      shape: const CircleBorder(),
      elevation: 4,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(
          icon,
          color: accent ? const Color(0xFF1A73E8) : context.eco.textPrimary,
        ),
      ),
    );
  }
}

/// The next turn: distance and instruction on dark green, "Then …" below.
/// Turns amber with a spinner while a new route loads.
class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({
    required this.icon,
    required this.distanceText,
    required this.instruction,
    required this.rerouting,
    required this.offRouteMeters,
    this.thenIcon,
    this.thenText,
  });

  final IconData icon;
  final String distanceText;
  final String instruction;
  final IconData? thenIcon;
  final String? thenText;
  final bool rerouting;
  final double offRouteMeters;

  @override
  Widget build(BuildContext context) {
    final offRoute = offRouteMeters > 40;
    final title = rerouting
        ? (offRoute ? 'Getting you back on track' : 'Updating your route')
        : distanceText;
    final subtitle = rerouting
        ? (offRoute
              ? 'You are ${formatDistance(offRouteMeters)} from the route'
              : 'One moment…')
        : instruction;

    return Semantics(
      liveRegion: true,
      label: rerouting ? '$title. $subtitle' : 'In $title, $subtitle',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: rerouting ? _amber : _forest,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: rerouting
                          ? Colors.white.withValues(alpha: 0.18)
                          : AppColors.mintGreen,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: rerouting
                          ? const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 3.5,
                                color: Colors.white,
                              ),
                            )
                          : Icon(icon, size: 34, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: rerouting ? 20 : 28,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (!rerouting && thenText != null) ...[
                const SizedBox(height: 10),
                Container(height: 1, color: Colors.white.withValues(alpha: 0.15)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      'Then',
                      style: TextStyle(color: Color(0xFFB5D5C4), fontSize: 13.5),
                    ),
                    const SizedBox(width: 8),
                    Icon(thenIcon, size: 18, color: const Color(0xFFB5D5C4)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        thenText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFB5D5C4),
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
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
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          Icon(Icons.edit_location_alt_outlined, color: eco.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Drag the pin to the entrance, then confirm.',
              style: TextStyle(color: eco.textPrimary),
            ),
          ),
          TextButton(onPressed: onConfirm, child: const Text('Confirm')),
        ],
      ),
    );
  }
}

/// Before starting: the place, walk / bike times and "Start directions".
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.space,
    required this.photo,
    required this.mode,
    required this.routesByMode,
    required this.loading,
    required this.onMode,
    required this.onStart,
    required this.onSteps,
    required this.onOpenExternal,
  });

  final GreenSpace space;
  final Widget photo;
  final TravelMode mode;
  final Map<TravelMode, RouteInfo> routesByMode;
  final bool loading;
  final ValueChanged<TravelMode> onMode;
  final VoidCallback onStart;
  final VoidCallback onSteps;
  final VoidCallback onOpenExternal;

  String _label(TravelMode m) {
    final r = routesByMode[m];
    final name = m == TravelMode.walking ? 'Walk' : 'Bike';
    if (r == null) return name;
    final time = formatDuration(r.durationSeconds);
    return m == mode ? '$time · ${formatDistance(r.distanceMeters)}' : time;
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final address = space.address?.trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              photo,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      space.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: eco.greenInk,
                      ),
                    ),
                    Text(
                      address.isEmpty
                          ? space.categoryLabel
                          : '${space.categoryLabel} · $address',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: eco.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Show steps',
                onPressed: onSteps,
                icon: Icon(Icons.format_list_bulleted, color: eco.accent),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: eco.surfaceMuted,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                for (final m in const [TravelMode.walking, TravelMode.cycling])
                  Expanded(
                    child: Semantics(
                      selected: m == mode,
                      button: true,
                      child: Material(
                        color: m == mode ? eco.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        elevation: m == mode ? 1 : 0,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: loading ? null : () => onMode(m),
                          child: SizedBox(
                            height: 44,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  m == TravelMode.walking
                                      ? Icons.directions_walk
                                      : Icons.directions_bike,
                                  size: 18,
                                  color: m == mode
                                      ? eco.accent
                                      : eco.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _label(m),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: m == mode
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: m == mode
                                          ? eco.greenInk
                                          : eco.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: loading ? null : onStart,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                  ),
                  icon: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.navigation_outlined),
                  label: const Text('Start directions'),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.outlined(
                tooltip: 'Open in Google Maps',
                onPressed: onOpenExternal,
                style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                icon: const Icon(Icons.map_outlined),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// While walking: the place, time and distance left, arrival time, a
/// progress bar for the whole trip, steps and End.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.placeName,
    required this.photo,
    required this.remainingTime,
    required this.remainingDistance,
    required this.arrivalTime,
    required this.fraction,
    required this.onSteps,
    required this.onEnd,
  });

  final String placeName;
  final Widget photo;
  final String remainingTime;
  final String remainingDistance;
  final String arrivalTime;
  final double fraction;
  final VoidCallback onSteps;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final percent = (fraction * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: _cardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              photo,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'To $placeName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: eco.textSecondary),
                    ),
                    Text.rich(
                      TextSpan(
                        text: remainingTime,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: eco.greenInk,
                        ),
                        children: [
                          TextSpan(
                            text: ' · $remainingDistance · $arrivalTime',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: eco.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Show steps',
                onPressed: onSteps,
                icon: const Icon(Icons.format_list_bulleted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: const Duration(milliseconds: 600),
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 6,
                color: context.isDarkMode
                    ? const Color(0xFF3DD68C)
                    : const Color(0xFF22A06B),
                backgroundColor: eco.surfaceMuted,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$percent% of the way',
                  style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
                ),
              ),
              OutlinedButton(
                onPressed: onEnd,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFE5483B),
                  side: const BorderSide(color: Color(0xFFE5483B), width: 1.5),
                  minimumSize: const Size(72, 40),
                  shape: const StadiumBorder(),
                ),
                child: const Text('End'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Inside the place, or within 20 m of it: start the visit from here.
class _ArrivedCard extends StatelessWidget {
  const _ArrivedCard({
    required this.placeName,
    required this.onStartVisit,
    required this.onNotNow,
  });

  final String placeName;
  final VoidCallback onStartVisit;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 36),
          padding: const EdgeInsets.fromLTRB(20, 46, 20, 12),
          decoration: _cardDecoration(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'You have arrived at $placeName',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: eco.greenInk,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Start your check-in when you are ready.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, color: eco.textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onStartVisit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: const Text('Start visit'),
              ),
              TextButton(onPressed: onNotNow, child: const Text('Not now')),
            ],
          ),
        ),
        // Leaf badge (no confetti here).
        TweenAnimationBuilder<double>(
          tween: Tween(
            begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0.4,
            end: 1,
          ),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutBack,
          builder: (_, s, child) => Transform.scale(scale: s, child: child),
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.isDarkMode
                  ? const Color(0xFF3DD68C)
                  : const Color(0xFF22A06B),
              border: Border.all(color: eco.surface, width: 5),
            ),
            child: const Icon(Icons.eco, color: Colors.white, size: 32),
          ),
        ),
      ],
    );
  }
}

/// All turns on a dotted timeline; the next one is highlighted.
class _StepsSheet extends StatelessWidget {
  const _StepsSheet({
    required this.steps,
    required this.activeIndex,
    required this.remainingTime,
    required this.remainingDistance,
  });

  final List<RouteStep> steps;
  final int activeIndex;
  final String remainingTime;
  final String remainingDistance;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final green = context.isDarkMode
        ? const Color(0xFF3DD68C)
        : const Color(0xFF22A06B);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Your route',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: eco.greenInk,
                  ),
                ),
              ),
              Text(
                '$remainingTime · $remainingDistance',
                style: TextStyle(color: eco.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < steps.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 36,
                    child: Column(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == activeIndex ? green : eco.mintLight,
                          ),
                          child: Icon(
                            maneuverIcon(steps[i].type),
                            size: 18,
                            color: i == activeIndex ? Colors.white : eco.accent,
                          ),
                        ),
                        if (i < steps.length - 1)
                          Expanded(
                            child: Container(
                              width: 2,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: eco.cardBorder,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            steps[i].instruction,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: i == activeIndex
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: i < activeIndex
                                  ? eco.textTertiary
                                  : eco.textPrimary,
                            ),
                          ),
                          if (steps[i].distance > 0)
                            Text(
                              formatDistance(steps[i].distance),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: eco.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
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
    final eco = context.eco;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.alt_route, size: 64, color: eco.accent),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: eco.textPrimary),
            ),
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
