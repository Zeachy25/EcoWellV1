import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';

/// Skeleton colours. A null colour comes from the current theme
/// (`context.eco`), so skeletons follow light and dark mode.
class SkeletonStyle {
  final Color? base;
  final Color? highlight;
  final Color? border;
  final bool mintHighlight;
  final BorderRadius borderRadius;
  final Duration duration;

  const SkeletonStyle({
    this.base,
    this.highlight,
    this.border,
    this.mintHighlight = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.duration = const Duration(milliseconds: 1400),
  });

  static const SkeletonStyle standard = SkeletonStyle();

  static const SkeletonStyle subtle = SkeletonStyle(
    mintHighlight: true,
    border: Colors.transparent,
  );

  Color baseOf(EcoColors eco) => base ?? eco.surfaceMuted;
  Color highlightOf(EcoColors eco) =>
      highlight ?? (mintHighlight ? eco.mintLight : eco.surface);
  Color borderOf(EcoColors eco) => border ?? eco.cardBorder;
}

class Skeleton extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius? borderRadius;
  final SkeletonStyle style;
  final bool animate;

  const Skeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius,
    this.style = SkeletonStyle.standard,
    this.animate = true,
  });

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.style.duration,
    );
    _slide = Tween<Offset>(
      begin: const Offset(-1, 0),
      end: const Offset(1, 0),
    ).animate(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant Skeleton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.style.duration != oldWidget.style.duration) {
      _controller.duration = widget.style.duration;
    }
    _syncAnimation();
  }

  void _syncAnimation() {
    final disabled = !widget.animate || MediaQuery.disableAnimationsOf(context);
    if (disabled) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? widget.style.borderRadius;
    final eco = context.eco;
    final base = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: widget.style.baseOf(eco),
        borderRadius: radius,
        border: Border.all(color: widget.style.borderOf(eco)),
      ),
    );

    if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
      return base;
    }

    return Stack(
      children: [
        base,
        Positioned.fill(
          child: ClipRRect(
            borderRadius: radius,
            child: SlideTransition(
              position: _slide,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.transparent,
                      widget.style.highlightOf(eco),
                      Colors.transparent,
                    ],
                    stops: const [0.25, 0.5, 0.75],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class SkeletonLine extends StatelessWidget {
  final double? width;
  final double height;
  final BorderRadius? borderRadius;
  final bool animate;

  const SkeletonLine({
    super.key,
    this.width,
    this.height = 12,
    this.borderRadius,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      width: width,
      height: height,
      borderRadius: borderRadius ?? const BorderRadius.all(Radius.circular(8)),
      animate: animate,
    );
  }
}

class SkeletonCircle extends StatelessWidget {
  final double size;
  final bool animate;

  const SkeletonCircle({super.key, required this.size, this.animate = true});

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      width: size,
      height: size,
      borderRadius: BorderRadius.all(Radius.circular(size / 2)),
      animate: animate,
    );
  }
}
