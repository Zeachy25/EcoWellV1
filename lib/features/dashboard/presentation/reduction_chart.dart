import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Bar chart of Stress Reduction Scores, oldest visit on the left.
/// Bars above the line = stress went down. Bars below = it went up.
/// Rounded outer ends, soft gradient fill, faint guide lines and a small
/// marker for zero, to match the dashboard's gradient-hero design.
class ReductionChart extends StatelessWidget {
  const ReductionChart({super.key, required this.values});

  final List<int> values;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 180,
      width: double.infinity,
      child: CustomPaint(
        painter: _ReductionPainter(
          values: values,
          up: AppColors.primaryGreen,
          upTip: AppColors.emerald,
          down: AppColors.scoreLow,
          axis: scheme.outlineVariant,
          text: scheme.onSurface,
        ),
      ),
    );
  }
}

class _ReductionPainter extends CustomPainter {
  _ReductionPainter({
    required this.values,
    required this.up,
    required this.upTip,
    required this.down,
    required this.axis,
    required this.text,
  });

  final List<int> values;
  final Color up;
  final Color upTip;
  final Color down;
  final Color axis;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final maxAbs = math.max(4, values.map((v) => v.abs()).reduce(math.max));
    final midY = size.height / 2;
    final usable = midY - 22; // room for the number labels

    // Faint guide lines halfway to the top and bottom.
    final guide = Paint()
      ..color = axis.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (final dy in [-usable / 2, usable / 2]) {
      canvas.drawLine(
        Offset(0, midY + dy),
        Offset(size.width, midY + dy),
        guide,
      );
    }
    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = axis
        ..strokeWidth = 1.5,
    );

    final slot = size.width / values.length;
    final barW = math.min(slot * 0.5, 34.0);
    const r = Radius.circular(9);

    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final h = (v.abs() / maxAbs) * usable;
      final x = i * slot + (slot - barW) / 2;

      if (v == 0) {
        // A small pill on the line so a zero visit is still visible.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, midY - 2, barW, 4),
            const Radius.circular(2),
          ),
          Paint()..color = axis,
        );
      } else if (v > 0) {
        final rect = Rect.fromLTWH(x, midY - h, barW, h);
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: r, topRight: r),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [up, upTip],
            ).createShader(rect),
        );
      } else {
        final rect = Rect.fromLTWH(x, midY, barW, h);
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, bottomLeft: r, bottomRight: r),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [down.withValues(alpha: 0.75), down],
            ).createShader(rect),
        );
      }

      final label = TextPainter(
        text: TextSpan(
          text: v > 0 ? '+$v' : '$v',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: text,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final labelX = x + (barW - label.width) / 2;
      final labelY = v >= 0 ? midY - h - label.height - 4 : midY + h + 4;
      label.paint(canvas, Offset(labelX, labelY));
    }
  }

  @override
  bool shouldRepaint(covariant _ReductionPainter old) =>
      old.values != values ||
      old.up != up ||
      old.upTip != upTip ||
      old.down != down ||
      old.axis != axis ||
      old.text != text;
}
