part of 'record_run_screen.dart';

// Widgets of the Quick Run record screen: map buttons, the floating stats
// card, the full-screen stats view and the bottom control sheet.

enum _GpsStatus { acquiring, ready, weak, unavailable }

const _tabular = [FontFeature.tabularFigures()];

// ---------------------------------------------------------------------------
// Small building blocks
// ---------------------------------------------------------------------------

/// White circle button floating on the map.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.active = false,
    this.label,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool active;

  /// Text instead of an icon (the "3D" button).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : context.eco.textPrimary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? AppColors.primaryGreen : context.eco.surface,
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: Colors.black38,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: label != null
                  ? Text(
                      label!,
                      style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    )
                  : Icon(icon, color: fg, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapButtons extends StatelessWidget {
  const _MapButtons({
    required this.tilt3d,
    required this.layersActive,
    required this.onLayers,
    required this.onToggle3d,
    required this.onRecenter,
  });

  final bool tilt3d;
  final bool layersActive;
  final VoidCallback onLayers;
  final VoidCallback onToggle3d;
  final VoidCallback onRecenter;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundButton(
          tooltip: 'Map style and green spaces',
          icon: Icons.layers_outlined,
          active: layersActive,
          onTap: onLayers,
        ),
        const SizedBox(height: 10),
        _RoundButton(
          tooltip: tilt3d ? 'Flat map' : '3D map',
          icon: Icons.view_in_ar,
          label: '3D',
          active: tilt3d,
          onTap: onToggle3d,
        ),
        const SizedBox(height: 10),
        _RoundButton(
          tooltip: 'Center on me',
          icon: Icons.my_location,
          onTap: onRecenter,
        ),
      ],
    );
  }
}

class _OfflineHint extends StatelessWidget {
  const _OfflineHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.forestDark.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 16, color: Colors.white),
          SizedBox(width: 6),
          Flexible(
            child: Text(
              'Offline — the run still records; the map may look blank.',
              style: TextStyle(color: Colors.white, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// "See green spaces nearby" pill, EcoWell's take on Strava's heatmap tip.
class _GreenSpaceHint extends StatelessWidget {
  const _GreenSpaceHint({required this.onTap, required this.onClose});

  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.eco.surface,
      elevation: 3,
      shadowColor: Colors.black38,
      shape: StadiumBorder(
        side: BorderSide(color: context.eco.mintSoft),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 4, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: context.eco.mintLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.park_rounded,
                  size: 18,
                  color: AppColors.primaryGreen,
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'See green spaces nearby',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: context.eco.textPrimary,
                    ),
                  ),
                  Text(
                    'Tap to show parks on your map',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.eco.textSecondary,
                    ),
                  ),
                ],
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                tooltip: 'Hide tip',
                onPressed: onClose,
                icon: Icon(Icons.close, color: context.eco.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stats
// ---------------------------------------------------------------------------

/// Header text and colours of the stats card for the current phase.
({String text, Color bg, Color fg, IconData? icon}) _statusLine(
  BuildContext context, {
  required RunPhase phase,
  required RunActivityType type,
  required _GpsStatus gps,
  required double? gpsAccuracy,
}) {
  return switch (phase) {
    RunPhase.recording => (
      text: type.label,
      bg: context.eco.surface,
      fg: context.eco.textPrimary,
      icon: type.icon,
    ),
    RunPhase.paused => (
      text: 'Paused',
      bg: AppColors.amberRating,
      fg: context.eco.textPrimary,
      icon: Icons.pause_rounded,
    ),
    RunPhase.idle || RunPhase.finished => switch (gps) {
      _GpsStatus.acquiring => (
        text: 'Acquiring GPS',
        bg: context.eco.infoLight,
        fg: context.eco.infoText,
        icon: Icons.gps_not_fixed,
      ),
      _GpsStatus.ready => (
        text: 'GPS ready',
        bg: context.eco.mintLight,
        fg: AppColors.primaryGreen,
        icon: Icons.gps_fixed,
      ),
      _GpsStatus.weak => (
        text: gpsAccuracy == null
            ? 'Weak GPS signal'
            : 'Weak GPS signal \u00b7 \u00b1${gpsAccuracy.round()} m',
        bg: context.eco.orangeLight,
        fg: context.eco.warningText,
        icon: Icons.gps_not_fixed,
      ),
      _GpsStatus.unavailable => (
        text: 'Location is off \u00b7 Tap to turn on',
        bg: context.eco.errorLight,
        fg: context.eco.errorText,
        icon: Icons.location_off_outlined,
      ),
    },
  };
}

/// The pace shown in the middle: live pace while moving, the average
/// otherwise (paused, or not enough recent movement).
({String value, String label}) _paceFor(
  RunState state,
  RunPhase phase,
  int? livePace,
) {
  if (phase == RunPhase.recording && livePace != null) {
    return (value: formatPace(livePace), label: 'Pace (/km)');
  }
  final avg = state.avgPaceSecondsPerKm;
  return (
    value: avg == null ? '-:--' : formatPace(avg),
    label: 'Avg. pace (/km)',
  );
}

/// Floating white card over the map: status strip + Time / Pace / Distance.
class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.state,
    required this.phase,
    required this.type,
    required this.gps,
    required this.gpsAccuracy,
    required this.livePace,
    required this.onEnableLocation,
    required this.onExpand,
  });

  final RunState state;
  final RunPhase phase;
  final RunActivityType type;
  final _GpsStatus gps;
  final double? gpsAccuracy;
  final int? livePace;
  final VoidCallback onEnableLocation;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final status = _statusLine(
      context,
      phase: phase,
      type: type,
      gps: gps,
      gpsAccuracy: gpsAccuracy,
    );
    final pace = _paceFor(state, phase, livePace);
    final locationOff = phase == RunPhase.idle && gps == _GpsStatus.unavailable;

    return Material(
      color: context.eco.surface,
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: locationOff ? onEnableLocation : onExpand,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              color: status.bg,
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  const SizedBox(width: 32),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (phase == RunPhase.recording)
                          const _RecordingDot()
                        else if (status.icon != null)
                          Icon(status.icon, size: 16, color: status.fg),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            status.text,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: status.fg,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Icon(
                      Icons.open_in_full_rounded,
                      size: 18,
                      color: status.fg.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _StatCell(
                  value: formatTimer(state.elapsedSeconds),
                  label: 'Time',
                  size: 24,
                ),
                _StatCell(value: pace.value, label: pace.label, size: 40),
                _StatCell(
                  value: formatKm(state.distanceMeters),
                  label: 'Distance (km)',
                  size: 24,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.value,
    required this.label,
    required this.size,
  });

  final String value;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: size,
                height: 1.05,
                fontWeight: FontWeight.w800,
                color: context.eco.textPrimary,
                fontFeatures: _tabular,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: context.eco.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small pulsing dot next to "Walk" / "Run" while recording.
class _RecordingDot extends StatefulWidget {
  const _RecordingDot();

  @override
  State<_RecordingDot> createState() => _RecordingDotState();
}

class _RecordingDotState extends State<_RecordingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_c),
      child: Container(
        width: 9,
        height: 9,
        decoration: const BoxDecoration(
          color: AppColors.scoreLow,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// The expanded stats (Strava's full-screen numbers), for a phone held in
/// the hand or strapped to the arm.
class _FullStatsView extends StatelessWidget {
  const _FullStatsView({
    required this.state,
    required this.phase,
    required this.livePace,
    required this.onCollapse,
  });

  final RunState state;
  final RunPhase phase;
  final int? livePace;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final paused = phase == RunPhase.paused;
    final pace = _paceFor(state, phase, livePace);

    Widget big(String value, String label, double size) => Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: size,
                height: 1,
                fontWeight: FontWeight.w800,
                color: context.eco.textPrimary,
                fontFeatures: _tabular,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: context.eco.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    return ColoredBox(
      color: context.eco.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              color: paused ? AppColors.amberRating : context.eco.surface,
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(
                children: [
                  const SizedBox(width: 44),
                  Expanded(
                    child: Text(
                      paused
                          ? 'Paused'
                          : phase == RunPhase.recording
                          ? state.type.label
                          : 'Ready',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: context.eco.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Show map',
                    onPressed: onCollapse,
                    icon: const Icon(Icons.close_fullscreen_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.eco.cardBorder),
            big(formatTimer(state.elapsedSeconds), 'Time', 72),
            const Divider(height: 1, indent: 32, endIndent: 32),
            big(pace.value, pace.label, 88),
            const Divider(height: 1, indent: 32, endIndent: 32),
            big(formatKm(state.distanceMeters), 'Distance (km)', 72),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom control sheet
// ---------------------------------------------------------------------------

class _ControlSheet extends StatelessWidget {
  const _ControlSheet({
    required this.phase,
    required this.type,
    required this.starting,
    required this.showGreenSpaces,
    required this.onPickType,
    required this.onStart,
    required this.onToggleGreenSpaces,
    required this.onPause,
    required this.onResume,
    required this.onFinish,
  });

  final RunPhase phase;
  final RunActivityType type;
  final bool starting;
  final bool showGreenSpaces;
  final VoidCallback onPickType;
  final VoidCallback onStart;
  final VoidCallback onToggleGreenSpaces;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final Widget content = switch (phase) {
      RunPhase.recording => _PillButton(
        key: const ValueKey('pause'),
        label: 'Pause',
        icon: Icons.pause_rounded,
        color: AppColors.primaryGreen,
        onTap: onPause,
      ),
      RunPhase.paused => Row(
        key: const ValueKey('paused'),
        children: [
          Expanded(
            child: _PillButton(
              label: 'Resume',
              icon: Icons.play_arrow_rounded,
              color: AppColors.primaryGreen,
              onTap: onResume,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PillButton(
              label: 'Finish',
              icon: Icons.sports_score_rounded,
              color: AppColors.forestDeep,
              onTap: onFinish,
            ),
          ),
        ],
      ),
      RunPhase.idle || RunPhase.finished => Row(
        key: const ValueKey('idle'),
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SheetAction(
            icon: type.icon,
            label: type.label,
            selected: true,
            onTap: onPickType,
          ),
          _StartButton(starting: starting, onTap: onStart),
          _SheetAction(
            icon: Icons.park_rounded,
            label: 'Green spaces',
            selected: showGreenSpaces,
            onTap: onToggleGreenSpaces,
          ),
        ],
      ),
    };

    return Container(
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 16, spreadRadius: -2),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: context.eco.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.96, end: 1).animate(
                      animation,
                    ),
                    child: child,
                  ),
                ),
                child: content,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big round Start button in the middle of the sheet.
class _StartButton extends StatelessWidget {
  const _StartButton({required this.starting, required this.onTap});

  final bool starting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Start recording',
          child: Material(
            color: AppColors.primaryGreen,
            shape: const CircleBorder(),
            elevation: 4,
            shadowColor: AppColors.primaryGreen.withValues(alpha: 0.5),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: starting ? null : onTap,
              child: SizedBox(
                width: 76,
                height: 76,
                child: Center(
                  child: starting
                      ? const SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.play_arrow_rounded,
                          size: 42,
                          color: Colors.white,
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Start',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.primaryGreen,
          ),
        ),
      ],
    );
  }
}

/// Grey circle + label beside the Start button (activity type, green
/// spaces).
class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 88,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: selected ? context.eco.mintLight : context.eco.surfaceMuted,
                shape: CircleBorder(
                  side: BorderSide(
                    color: selected ? context.eco.mintSoft : Colors.transparent,
                  ),
                ),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(
                      icon,
                      color: selected
                          ? AppColors.primaryGreen
                          : context.eco.textSecondary,
                    ),
                  ),
                ),
              ),
              if (selected)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(
                      Icons.check,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: context.eco.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width rounded button (Pause, Resume, Finish).
class _PillButton extends StatelessWidget {
  const _PillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 26),
        label: Text(label),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sheets
// ---------------------------------------------------------------------------

class _LayerChoice {
  const _LayerChoice(this.mapType, this.showGreenSpaces);
  final MapType mapType;
  final bool showGreenSpaces;
}

/// Map style (standard / satellite / terrain) and the green-space overlay.
class _LayersSheet extends StatefulWidget {
  const _LayersSheet({required this.mapType, required this.showGreenSpaces});

  final MapType mapType;
  final bool showGreenSpaces;

  @override
  State<_LayersSheet> createState() => _LayersSheetState();
}

class _LayersSheetState extends State<_LayersSheet> {
  late MapType _type = widget.mapType;
  late bool _green = widget.showGreenSpaces;

  static const _styles = [
    (MapType.normal, 'Standard', Icons.map_outlined),
    (MapType.hybrid, 'Satellite', Icons.satellite_alt_outlined),
    (MapType.terrain, 'Terrain', Icons.terrain_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Map style',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (type, label, icon) in _styles)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _StyleTile(
                        label: label,
                        icon: icon,
                        selected: _type == type,
                        onTap: () => setState(() => _type = type),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(
                Icons.park_rounded,
                color: AppColors.primaryGreen,
              ),
              title: const Text('Green spaces'),
              subtitle: const Text('Show registered parks on the map'),
              value: _green,
              onChanged: (v) => setState(() => _green = v),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                shape: const StadiumBorder(),
              ),
              onPressed: () =>
                  Navigator.pop(context, _LayerChoice(_type, _green)),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleTile extends StatelessWidget {
  const _StyleTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? context.eco.mintLight : context.eco.surfaceMuted,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primaryGreen : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: selected
                    ? AppColors.primaryGreen
                    : context.eco.textSecondary,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? AppColors.primaryGreen
                      : context.eco.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Walk / Run picker, opened from the activity circle.
class _TypeSheet extends StatelessWidget {
  const _TypeSheet({required this.selected});

  final RunActivityType selected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                'Choose an activity',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            for (final type in RunActivityType.values)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                selected: type == selected,
                selectedTileColor: context.eco.mintLight,
                selectedColor: AppColors.primaryGreen,
                leading: Icon(type.icon),
                title: Text(
                  type.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: type == selected
                    ? const Icon(Icons.check_circle_rounded)
                    : null,
                onTap: () => Navigator.pop(context, type),
              ),
          ],
        ),
      ),
    );
  }
}
