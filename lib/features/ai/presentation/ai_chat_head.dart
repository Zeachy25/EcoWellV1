import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../data/ai_inbox.dart';
import 'ai_assets.dart';

/// A messenger-style floating button that opens the AI chat.
///
/// It sits inside the main app frame, so it appears on Home, Explore, Map and
/// Dashboard. The user can drag it around; the last position is remembered on
/// this phone. This is an in-app bubble, not a system overlay, so it needs no
/// extra Android permission.
///
/// Like a Messenger chat head, a message the assistant writes first pops
/// out beside the bubble for a few seconds (text only), then hides by
/// itself; a red count stays on the bubble until the chat is opened.
class AiChatHead extends ConsumerStatefulWidget {
  const AiChatHead({super.key, required this.area, this.bubbleKey});

  final Size area;

  /// Put on the bubble itself, so the app tour can highlight exactly the
  /// bubble. (A key on this widget would measure the whole screen, because
  /// it fills the frame to let the bubble move anywhere.)
  final GlobalKey? bubbleKey;

  @override
  ConsumerState<AiChatHead> createState() => _AiChatHeadState();
}

class _AiChatHeadState extends ConsumerState<AiChatHead>
    with SingleTickerProviderStateMixin {
  /// How long a new message shows beside the bubble.
  static const _previewTime = Duration(seconds: 5);

  late final AiInbox _inbox;
  Timer? _previewTimer;
  Timer? _waitTimer;

  /// The message showing beside the bubble right now.
  String? _showing;
  static const _bubbleSize = 64.0;
  static const _edge = 12.0;
  static const _prefsX = 'ai_chat_head_x';
  static const _prefsY = 'ai_chat_head_y';

  late final AnimationController _idle;
  late final Animation<double> _bounce;

  SharedPreferences? _prefs;
  double? _left;
  double? _top;
  bool _dragging = false;
  bool _touched = false;
  double _dragDistance = 0;
  Offset _dragStart = Offset.zero;
  double _startLeft = 0;
  double _startTop = 0;

  double get _maxLeft =>
      math.max(_edge, widget.area.width - _bubbleSize - _edge);
  double get _maxTop =>
      math.max(_edge, widget.area.height - _bubbleSize - _edge);

  double get _resolvedLeft =>
      (_left ?? _maxLeft).clamp(_edge, _maxLeft).toDouble();

  double get _resolvedTop =>
      (_top ?? widget.area.height * 0.68).clamp(_edge, _maxTop).toDouble();

  @override
  void initState() {
    super.initState();
    _idle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _bounce = Tween<double>(begin: 1, end: 1.035).animate(
      CurvedAnimation(parent: _idle, curve: Curves.easeInOut),
    );
    _loadPosition();
    _inbox = ref.read(aiInboxProvider);
    _inbox.addListener(_onInbox);
    unawaited(_inbox.load());
    // Checks every second whether a waiting message can pop out now (the
    // bubble's screen may be covered, e.g. by a visit or the stress check).
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onInbox());
  }

  @override
  void dispose() {
    _inbox.removeListener(_onInbox);
    _previewTimer?.cancel();
    _waitTimer?.cancel();
    _idle.dispose();
    super.dispose();
  }

  void _onInbox() {
    if (!mounted) return;
    final text = _inbox.preview;
    // Only while the bubble can be seen: no other screen on top.
    final visible = ModalRoute.of(context)?.isCurrent ?? true;
    if (text != null && visible && _showing == null) {
      _inbox.previewShown();
      setState(() => _showing = text);
      _previewTimer?.cancel();
      _previewTimer = Timer(_previewTime, () {
        if (mounted) setState(() => _showing = null);
      });
    } else if (_inbox.unread != _shownUnread) {
      setState(() {}); // the count changed
    }
    _shownUnread = _inbox.unread;
  }

  int _shownUnread = 0;

  Future<void> _loadPosition() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final x = prefs.getDouble(_prefsX);
    final y = prefs.getDouble(_prefsY);
    setState(() {
      _prefs = prefs;
      if (_touched) return;
      _left = x == null ? null : x * _maxLeft;
      _top = y == null ? null : y * _maxTop;
    });
    if (_touched) await _savePosition();
  }

  Future<void> _savePosition() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final x = _maxLeft <= 0 ? 0.0 : _resolvedLeft / _maxLeft;
    final y = _maxTop <= 0 ? 0.0 : _resolvedTop / _maxTop;
    await prefs.setDouble(_prefsX, x.clamp(0, 1).toDouble());
    await prefs.setDouble(_prefsY, y.clamp(0, 1).toDouble());
  }

  void _onPanStart(DragStartDetails details) {
    _touched = true;
    _dragStart = details.globalPosition;
    _startLeft = _resolvedLeft;
    _startTop = _resolvedTop;
    _dragDistance = 0;
    setState(() => _dragging = true);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    _dragDistance += details.delta.distance;
    final nextLeft = (_startLeft + details.globalPosition.dx - _dragStart.dx)
        .clamp(_edge, _maxLeft)
        .toDouble();
    final nextTop = (_startTop + details.globalPosition.dy - _dragStart.dy)
        .clamp(_edge, _maxTop)
        .toDouble();
    setState(() {
      _left = nextLeft;
      _top = nextTop;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    setState(() => _dragging = false);
    _savePosition();
  }

  Widget _mascot() {
    return Image.asset(
      AiAssets.icon,
      width: _bubbleSize,
      height: _bubbleSize,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.auto_awesome,
        color: context.eco.accent,
        size: _bubbleSize * 0.5,
      ),
    );
  }

  void _openChat() {
    final wasDrag = _dragDistance > 8;
    _dragDistance = 0;
    if (wasDrag) return;
    _previewTimer?.cancel();
    setState(() => _showing = null);
    context.push('/ai');
  }

  /// The red count, top right of the bubble.
  Widget _badge(int count) => Positioned(
    right: 0,
    top: 0,
    child: Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFE53935),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    ),
  );

  /// The message beside the bubble: on its left when the bubble is on the
  /// right half of the screen, else on its right.
  Widget _preview(String text) {
    const width = 236.0;
    final onRight = _resolvedLeft + _bubbleSize / 2 > widget.area.width / 2;
    final left = onRight
        ? math.max(_edge, _resolvedLeft - width - 10)
        : math.min(
            widget.area.width - width - _edge,
            _resolvedLeft + _bubbleSize + 10,
          );
    return Positioned(
      left: left,
      bottom: widget.area.height - _resolvedTop - _bubbleSize + 4,
      width: width,
      child: GestureDetector(
        onTap: _openChat,
        child: Semantics(
          liveRegion: true,
          child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          builder: (context, t, child) => Opacity(
            opacity: t.clamp(0, 1),
            child: Transform.scale(
              scale: 0.85 + 0.15 * t,
              alignment: onRight ? Alignment.bottomRight : Alignment.bottomLeft,
              child: child,
            ),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: context.eco.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(onRight ? 20 : 6),
                bottomRight: Radius.circular(onRight ? 6 : 20),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x38000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            // Read out by screen readers as it appears.
            child: Text(
              text,
              semanticsLabel: 'EcoWell Assistant: $text',
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: context.eco.textPrimary,
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.area.width <= _bubbleSize || widget.area.height <= _bubbleSize) {
      return const SizedBox.shrink();
    }

    final unread = _inbox.unread;
    final showing = _showing;
    // Fills the frame but lets touches through everywhere except the
    // bubble and its message.
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (showing != null) _preview(showing),
          _head(unread),
        ],
      ),
    );
  }

  Widget _head(int unread) {
    return Positioned(
      left: _resolvedLeft,
      top: _resolvedTop,
      child: Semantics(
        button: true,
        label: unread > 0
            ? 'Open EcoWell AI assistant, $unread new'
            : 'Open EcoWell AI assistant',
        child: Tooltip(
          message: 'Ask EcoWell AI',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _openChat,
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            child: AnimatedBuilder(
              animation: _bounce,
              builder: (context, child) => Transform.scale(
                scale: _bounce.value,
                child: child,
              ),
              child: AnimatedScale(
                scale: _dragging ? 1.08 : 1,
                duration: const Duration(milliseconds: 120),
                child: SizedBox(
                  key: widget.bubbleKey,
                  width: _bubbleSize,
                  height: _bubbleSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.translate(
                        offset: Offset(0, _bubbleSize * 0.05),
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: _bubbleSize * 0.06,
                            sigmaY: _bubbleSize * 0.06,
                          ),
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              AppColors.forestDark.withValues(alpha: 0.24),
                              BlendMode.srcIn,
                            ),
                            child: _mascot(),
                          ),
                        ),
                      ),
                      _mascot(),
                      if (unread > 0) _badge(unread),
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
