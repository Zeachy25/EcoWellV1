import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../community/presentation/user_avatar.dart';
import '../domain/place_review.dart';

// Small pieces shared by the review screen, the place page and Home.
// Gold stars always mean the overall experience; the green sound icon always
// means the quiet level, so the two scores are never mixed up.

/// Icon for a quiet level (1..5).
IconData quietLevelIcon(int level) => switch (level) {
  1 => Icons.volume_off_outlined,
  2 => Icons.volume_up_outlined,
  3 => Icons.volume_down_outlined,
  _ => Icons.volume_mute_outlined,
};

/// Read-only row of 5 gold stars. [value] may be fractional (4.5).
class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.value, this.size = 16});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final off = context.eco.cardBorder;
    return Semantics(
      label: '${value.toStringAsFixed(1)} out of 5 stars',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++)
              Icon(
                value >= i
                    ? Icons.star_rounded
                    : value >= i - 0.5
                    ? Icons.star_half_rounded
                    : Icons.star_rounded,
                size: size,
                color: value >= i - 0.5 ? AppColors.amberRating : off,
              ),
          ],
        ),
      ),
    );
  }
}

/// Green pill with the sound icon: "Quiet", "Very noisy"...
class QuietChip extends StatelessWidget {
  const QuietChip({super.key, required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: context.eco.mintLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(quietLevelIcon(level), size: 14, color: context.eco.accent),
          const SizedBox(width: 4),
          Text(
            quietLabelForLevel(level),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.eco.accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// One review: avatar, name, date, stars, quiet chip, text and tags.
class ReviewTile extends StatelessWidget {
  const ReviewTile({super.key, required this.review, this.showDivider = true});

  final PlaceReview review;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: context.eco.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: context.eco.cardBorder)),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(
            name: review.authorName,
            url: review.authorAvatar,
            radius: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        review.authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.eco.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      review.edited
                          ? '${timeAgo(review.updatedAt)} · updated'
                          : timeAgo(review.createdAt),
                      style: muted,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ReviewScores(review: review),
                if (review.body != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    review.body!,
                    style: TextStyle(
                      height: 1.45,
                      color: context.eco.textPrimary,
                    ),
                  ),
                ],
                if (review.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ReviewTagChips(tags: review.tags),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stars (when given) and the quiet chip of one review.
class ReviewScores extends StatelessWidget {
  const ReviewScores({super.key, required this.review});

  final PlaceReview review;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (review.rating != null)
          RatingStars(value: review.rating!.toDouble(), size: 15),
        QuietChip(level: review.quietLevel),
      ],
    );
  }
}

class ReviewTagChips extends StatelessWidget {
  const ReviewTagChips({super.key, required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final t in tags)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: context.eco.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              reviewTagLabel(t),
              style: TextStyle(
                fontSize: 12,
                color: context.eco.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}
