import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../community/domain/post_attachment.dart';
import '../data/run_repository.dart';
import '../domain/run_models.dart';
import '../domain/run_route.dart';
import 'run_map_markers.dart';
import 'run_map_styles.dart';

/// One saved Quick Run: the route on a map with "Play route", then the
/// numbers, how it felt, notes, splits and Delete. Opened from the run
/// history and from the dashboard.
class RunDetailScreen extends ConsumerStatefulWidget {
  const RunDetailScreen({super.key, required this.record});

  final RunRecord record;

  @override
  ConsumerState<RunDetailScreen> createState() => _RunDetailScreenState();
}

class _RunDetailScreenState extends ConsumerState<RunDetailScreen> {
  late final RunTimeline? _timeline = RunTimeline.of(widget.record);
  RunMarkerIcons? _icons;
  bool _iconsRequested = false;
  bool _deleting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_iconsRequested) return;
    _iconsRequested = true;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    unawaited(
      RunMarkerIcons.load(ratio).then((icons) {
        if (mounted) setState(() => _icons = icons);
      }),
    );
  }

  Future<void> _fit(GoogleMapController map) async {
    final timeline = _timeline;
    if (timeline == null) return;
    // Wait one frame so the map has its size.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await map.moveCamera(
        CameraUpdate.newLatLngBounds(routeBounds(timeline.points), 56),
      );
    } catch (e) {
      logDebug('Run detail map fit failed: $e');
    }
  }

  Future<void> _confirmDelete() async {
    final record = widget.record;
    final delete = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this run?'),
        content: Text(
          'The ${record.type.label.toLowerCase()} from '
          '${formatShortDate(record.startedAt)} will be removed '
          'from this phone and your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (delete != true || !mounted) return;
    setState(() => _deleting = true);
    await ref.read(runRepositoryProvider).delete(record);
    ref.invalidate(runHistoryProvider);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final eco = context.eco;
    final timeline = _timeline;
    final mapHeight = math.min(
      380.0,
      MediaQuery.sizeOf(context).height * 0.44,
    );
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: eco.surface,
      body: Stack(
        children: [
          // ---- map ------------------------------------------------------
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: mapHeight,
            child: timeline == null
                ? const _NoRouteMap()
                : GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: timeline.points[timeline.points.length ~/ 2],
                      zoom: 15,
                    ),
                    style: context.isDarkMode
                        ? runDarkMapStyle
                        : runLightMapStyle,
                    // Keeps the route clear of the panel's rounded edge.
                    padding: const EdgeInsets.only(bottom: 28),
                    polylines: {
                      Polyline(
                        polylineId: const PolylineId('casing'),
                        points: timeline.points,
                        width: 9,
                        color: runCasing,
                        jointType: JointType.round,
                        startCap: Cap.roundCap,
                        endCap: Cap.roundCap,
                        zIndex: 1,
                      ),
                      Polyline(
                        polylineId: const PolylineId('route'),
                        points: timeline.points,
                        width: 5,
                        color: context.isDarkMode ? runGreenBright : runGreen,
                        jointType: JointType.round,
                        startCap: Cap.roundCap,
                        endCap: Cap.roundCap,
                        zIndex: 2,
                      ),
                    },
                    markers: {
                      if (_icons != null) ...{
                        Marker(
                          markerId: const MarkerId('start'),
                          position: timeline.points.first,
                          icon: _icons!.start,
                          anchor: const Offset(0.5, 0.5),
                        ),
                        Marker(
                          markerId: const MarkerId('finish'),
                          position: timeline.points.last,
                          icon: _icons!.finish,
                          anchor: const Offset(0.5, 0.5),
                        ),
                      },
                    },
                    myLocationEnabled: false,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    mapToolbarEnabled: false,
                    compassEnabled: false,
                    rotateGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    onMapCreated: (m) => unawaited(_fit(m)),
                  ),
          ),
          Positioned(
            left: 16,
            top: topInset + 8,
            child: _RoundIconButton(
              icon: Icons.arrow_back,
              tooltip: 'Back',
              onPressed: () => context.pop(),
            ),
          ),
          Positioned(
            right: 16,
            top: topInset + 8,
            child: _RoundIconButton(
              icon: Icons.ios_share,
              tooltip: 'Share to Explore',
              onPressed: () =>
                  context.push('/post/new', extra: RunAttachment(r)),
            ),
          ),
          if (timeline != null)
            Positioned(
              right: 16,
              top: mapHeight - 28 - 16 - 48,
              child: _PlayRouteButton(
                onPressed: () => context.push('/runs/playback', extra: r),
              ),
            ),

          // ---- panel ----------------------------------------------------
          Positioned(
            left: 0,
            right: 0,
            top: mapHeight - 28,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: eco.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: eco.cardBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Header(record: r),
                  const SizedBox(height: 18),
                  _StatsRow(record: r),
                  if (r.feeling != null) ...[
                    const SizedBox(height: 14),
                    _FeelingCard(feeling: r.feeling!),
                  ],
                  if (r.description != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      r.description!,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: eco.textPrimary,
                      ),
                    ),
                  ],
                  if (timeline != null) _Splits(splits: timeline.splits()),
                  if (r.privateNotes != null) ...[
                    const SizedBox(height: 18),
                    _PrivateNotes(text: r.privateNotes!),
                  ],
                  const SizedBox(height: 24),
                  OutlinedButton.icon(
                    onPressed: _deleting ? null : _confirmDelete,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: eco.errorText,
                      side: BorderSide(
                        color: eco.errorText.withValues(alpha: 0.35),
                        width: 1.5,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete run'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final synced = record.status == RunStatus.synced;
    final d = record.startedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: eco.mintLight,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(record.type.icon, size: 15, color: eco.accent),
                  const SizedBox(width: 4),
                  Text(
                    record.type.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: eco.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              synced ? Icons.check : Icons.cloud_off,
              size: 15,
              color: eco.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              synced ? 'Synced' : 'Waiting to sync',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: eco.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          record.displayTitle,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: eco.greenInk,
          ),
        ),
        const SizedBox(height: 4),
        // Start time only: the saved end time is when Save was tapped.
        Text(
          '${formatFullDate(d)} · ${formatTime(d)}',
          style: TextStyle(fontSize: 14, color: eco.textSecondary),
        ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final pace = record.avgPaceSecondsPerKm;
    final divider = BorderSide(color: eco.cardBorder);
    Widget stat(String value, String label, {Border? border}) => Expanded(
      child: Container(
        decoration: BoxDecoration(border: border),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: eco.greenInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: eco.textSecondary),
            ),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
      decoration: BoxDecoration(
        color: eco.surfaceMuted,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          stat(formatKm(record.distanceMeters), 'Distance (km)'),
          stat(
            formatTimer(record.durationSeconds),
            'Time',
            border: Border(left: divider, right: divider),
          ),
          if (record.shownMovingSeconds case final moving?)
            stat(
              formatTimer(moving),
              'Moving time',
              border: Border(right: divider),
            ),
          stat(
            pace == null ? '-' : formatPace(pace),
            'Avg pace (/km)',
          ),
        ],
      ),
    );
  }
}

class _FeelingCard extends StatelessWidget {
  const _FeelingCard({required this.feeling});

  /// 1-5, already checked by the model.
  final int feeling;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: eco.cardBorder),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: eco.mintLight,
              shape: BoxShape.circle,
            ),
            child: Text(
              runFeelingEmojis[feeling - 1],
              style: const TextStyle(fontSize: 20),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How you felt',
                style: TextStyle(fontSize: 12, color: eco.textSecondary),
              ),
              Text(
                runFeelingLabels[feeling - 1],
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: eco.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pace per kilometre as bars: the faster the split, the longer the bar.
class _Splits extends StatelessWidget {
  const _Splits({required this.splits});

  final List<RunSplit> splits;

  @override
  Widget build(BuildContext context) {
    if (splits.isEmpty) return const SizedBox.shrink();
    final eco = context.eco;
    final paces = [for (final s in splits) s.paceSecondsPerKm];
    final fastest = paces.reduce(math.min);
    final slowest = paces.reduce(math.max);
    // A split twice as slow as the fastest still gets a visible bar.
    final double floor = math.max(1.0, slowest * 1.15 - fastest);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 22),
        Text(
          'Splits',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: eco.greenInk,
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < splits.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  child: Text(
                    splits[i].isWholeKm
                        ? '${splits[i].number} km'
                        : splits[i].km.toStringAsFixed(2),
                    style: TextStyle(fontSize: 13.5, color: eco.textSecondary),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: (1 - (paces[i] - fastest) / floor)
                          .clamp(0.25, 1.0)
                          .toDouble(),
                      minHeight: 10,
                      backgroundColor: eco.surfaceMuted,
                      color: !splits[i].isWholeKm
                          ? AppColors.jade.withValues(alpha: 0.55)
                          : paces[i] == fastest
                          ? AppColors.mintGreen
                          : AppColors.jade,
                    ),
                  ),
                ),
                SizedBox(
                  width: 56,
                  child: Text(
                    formatPace(paces[i]),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: eco.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        Text(
          'Pace per kilometre. The fastest split has the brightest bar.',
          style: TextStyle(fontSize: 12, color: eco.textSecondary),
        ),
      ],
    );
  }
}

class _PrivateNotes extends StatelessWidget {
  const _PrivateNotes({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: eco.orangeLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 18, color: eco.warningText),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Private notes · only you can see this',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: eco.warningText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: TextStyle(fontSize: 14, color: eco.textPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoRouteMap extends StatelessWidget {
  const _NoRouteMap();

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return ColoredBox(
      color: eco.surfaceMuted,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_outlined, size: 48, color: eco.textTertiary),
            const SizedBox(height: 8),
            Text(
              'No GPS route was recorded for this run.',
              style: TextStyle(color: eco.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.eco.surface,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: context.eco.textPrimary),
      ),
    );
  }
}

class _PlayRouteButton extends StatelessWidget {
  const _PlayRouteButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: runForest,
      shape: const StadiumBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(12, 12, 18, 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: AppColors.mintGreen,
                child: Icon(Icons.play_arrow, size: 16, color: Colors.white),
              ),
              SizedBox(width: 8),
              Text(
                'Play route',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
