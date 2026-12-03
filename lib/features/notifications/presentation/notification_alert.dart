import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/eco_colors.dart';
import '../domain/app_notification.dart';
import 'notification_tile.dart';

OverlayEntry? _current;

/// Slides a small card down from the top for a few seconds: "Mika Santos
/// hearted your post." Tap opens it, swipe up hides it. A newer alert
/// replaces the one on screen.
void showNotificationAlert(
  BuildContext context,
  NotificationGroup group, {
  required VoidCallback onTap,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _current?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Alert(
      group: group,
      onTap: onTap,
      onGone: () {
        if (_current == entry) _current = null;
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
  unawaited(HapticFeedback.lightImpact());
}

class _Alert extends StatefulWidget {
  const _Alert({
    required this.group,
    required this.onTap,
    required this.onGone,
  });

  final NotificationGroup group;
  final VoidCallback onTap;
  final VoidCallback onGone;

  @override
  State<_Alert> createState() => _AlertState();
}

class _AlertState extends State<_Alert> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 4), _hide);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _hide() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    if (mounted) await _ctrl.reverse();
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final g = widget.group;
    final top = MediaQuery.viewPaddingOf(context).top + 8;
    final path = g.first.photoPath;
    return Positioned(
      left: 12,
      right: 12,
      top: top,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, -1.4),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic)),
        child: GestureDetector(
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -100) _hide();
          },
          child: Semantics(
            liveRegion: true,
            button: true,
            label: g.sentence,
            excludeSemantics: true,
            child: Material(
              color: eco.surface,
              elevation: 10,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  widget.onTap();
                  _hide();
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      NotificationAvatar(group: g, radius: 21),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          g.sentence,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: eco.textPrimary,
                          ),
                        ),
                      ),
                      if (path != null && path.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        NotificationThumb(path: path, size: 40),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
