import 'package:flutter/material.dart';

/// A round 3D badge image with a soft coloured glow and two rings that
/// pulse outward, one after the other. Used by onboarding and the
/// location screen.
class GlowBadge extends StatefulWidget {
  const GlowBadge({
    super.key,
    required this.image,
    required this.color,
    required this.size,
  });

  /// Asset path of the round badge picture.
  final String image;

  /// Colour of the glow and rings.
  final Color color;

  /// Diameter of the badge itself (the glow reaches a little further).
  final double size;

  @override
  State<GlowBadge> createState() => _GlowBadgeState();
}

class _GlowBadgeState extends State<GlowBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect "remove animations" in the phone's accessibility settings.
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final color = widget.color;
    final ringInset = size * 0.08;

    Widget ring(double t) {
      // t runs 0 → 1: the ring grows and fades out.
      final grow = Curves.easeOut.transform(t.clamp(0.0, 1.0));
      return IgnorePointer(
        child: Transform.scale(
          scale: 1 + 0.22 * grow,
          child: Container(
            width: size + ringInset * 2,
            height: size + ringInset * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withValues(alpha: 0.75 * (1 - grow)),
                width: 2,
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Soft glow behind the badge
          Positioned(
            left: -size * 0.15,
            top: -size * 0.15,
            right: -size * 0.15,
            bottom: -size * 0.15,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    color.withValues(alpha: 0.33),
                    color.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.7],
                ),
              ),
            ),
          ),
          // Two pulsing rings, half a cycle apart, plus a faint fixed halo
          OverflowBox(
            maxWidth: size * 2,
            maxHeight: size * 2,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) {
                final t = _pulse.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: size + ringInset * 2,
                      height: size + ringInset * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color.withValues(alpha: 0.45),
                          width: 1.5,
                        ),
                      ),
                    ),
                    if (_pulse.isAnimating) ...[
                      ring(t / 0.7),
                      ring(((t + 0.5) % 1) / 0.7),
                    ],
                  ],
                );
              },
            ),
          ),
          // The badge picture
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.4),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                widget.image,
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
