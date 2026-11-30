import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../data/review_repository.dart';
import '../domain/place_review.dart';
import 'all_reviews_sheet.dart';
import 'place_review_form.dart';
import 'review_widgets.dart';

/// Reviews on the place page: the Overall and Quiet level cards, "What
/// people say", the signed-in user's own review and the newest reviews.
/// Shows the last saved copy when offline.
class PlaceReviewsSection extends ConsumerStatefulWidget {
  const PlaceReviewsSection({super.key, required this.space});

  final GreenSpace space;

  @override
  ConsumerState<PlaceReviewsSection> createState() =>
      _PlaceReviewsSectionState();
}

class _PlaceReviewsSectionState extends ConsumerState<PlaceReviewsSection> {
  static const _previewCount = 3;

  ReviewSummary? _summary;
  List<PlaceReview> _reviews = const [];
  bool _loading = true;
  bool _failed = false;

  ReviewRepository get _repo => ref.read(reviewRepositoryProvider);
  String get _placeId => widget.space.id;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final cachedSummary = await _repo.readCachedSummary(_placeId);
      final cachedReviews = await _repo.readCachedReviews(_placeId);
      if (mounted && cachedSummary != null) {
        setState(() {
          _summary = cachedSummary;
          _reviews = (cachedReviews ?? const []).take(_previewCount).toList();
          _loading = false;
        });
      }
    } catch (e) {
      logDebug('Could not read cached reviews: $e');
    }

    try {
      final results = await Future.wait([
        _repo.fetchSummary(_placeId),
        _repo.fetchReviews(_placeId, limit: _previewCount),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as ReviewSummary;
        _reviews = results[1] as List<PlaceReview>;
        _loading = false;
        _failed = false;
      });
    } catch (e) {
      logDebug('Place reviews error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _summary == null;
      });
    }
  }

  Future<void> _editMine(PlaceReview mine) async {
    if (!ref.read(isOnlineProvider)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Editing needs a connection. You are offline now.'),
        ),
      );
      return;
    }
    final changed = await openReviewEditor(
      context,
      placeName: widget.space.name,
      existing: mine,
      save: (input) => _repo.save(_placeId, input),
    );
    if (changed == null || !mounted) return;
    ref.invalidate(greenSpacesProvider); // Home and the map show the new stars
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (_loading && summary == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: CommentsSkeleton(),
      );
    }
    if (summary == null) {
      return _NoteCard(
        text: _failed
            ? 'Reviews could not be loaded.'
            : 'No reviews yet. Visit and check in to write the first one.',
        action: _failed
            ? TextButton(onPressed: _load, child: const Text('Retry'))
            : null,
      );
    }
    if (summary.reviewCount == 0) {
      return const _NoteCard(
        text: 'No reviews yet. Visit and check in to write the first one.',
      );
    }

    final mine = summary.mine;
    final others = [
      for (final r in _reviews)
        if (r.userId != mine?.userId) r,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ScoreCards(summary: summary),
        if (summary.reviewCount >= minReviewsForTags &&
            summary.tagCounts.isNotEmpty) ...[
          const SizedBox(height: 22),
          const _Heading('What people say'),
          const SizedBox(height: 12),
          _TagBars(summary: summary),
        ],
        if (mine != null) ...[
          const SizedBox(height: 22),
          _YourReviewCard(review: mine, onEdit: () => _editMine(mine)),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: _Heading('Reviews (${summary.reviewCount})')),
            TextButton(
              onPressed: () => showAllReviewsSheet(
                context,
                placeId: _placeId,
                placeName: widget.space.name,
              ),
              child: const Text('See all'),
            ),
          ],
        ),
        if (others.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Only your review so far.',
              style: TextStyle(color: context.eco.textSecondary),
            ),
          )
        else
          for (final (i, r) in others.indexed)
            ReviewTile(review: r, showDivider: i < others.length - 1),
      ],
    );
  }
}

/// Overall stars (gold) next to the quiet level (green).
class _ScoreCards extends StatelessWidget {
  const _ScoreCards({required this.summary});

  final ReviewSummary summary;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final rating = summary.ratingAvg;
    final quiet = summary.quietAvg;
    final rated = summary.ratedCount;
    final label = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.8,
      color: eco.textSecondary,
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('OVERALL', style: label),
                  const SizedBox(height: 4),
                  if (rating == null)
                    Text(
                      'No stars yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: eco.textSecondary,
                      ),
                    )
                  else ...[
                    Text.rich(
                      TextSpan(
                        text: rating.toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                        children: [
                          TextSpan(
                            text: ' / 5',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: eco.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    RatingStars(value: rating, size: 15),
                    const SizedBox(height: 8),
                    for (var stars = 5; stars >= 1; stars--)
                      _Bar(
                        label: '$stars',
                        fraction: rated == 0
                            ? 0
                            : summary.starCounts[stars - 1] / rated,
                        color: AppColors.amberRating,
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('QUIET LEVEL', style: label),
                  const SizedBox(height: 8),
                  if (quiet != null) ...[
                    Row(
                      children: [
                        Icon(
                          quietLevelIcon(quiet.round()),
                          size: 22,
                          color: eco.accent,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            quietLabelFor(quiet),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: eco.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${quiet.toStringAsFixed(1)} of 5 · '
                      '${reviewCountLabel(summary.reviewCount)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: eco.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    _QuietMeter(average: quiet),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Noisy → Very quiet scale with a marker at the average.
class _QuietMeter extends StatelessWidget {
  const _QuietMeter({required this.average});

  final double average;

  static const _colors = [
    Color(0xFFE9D9CF),
    Color(0xFFEDE3C8),
    Color(0xFFDCE6C9),
    Color(0xFF7CCB9F),
    AppColors.primaryGreen,
  ];

  @override
  Widget build(BuildContext context) {
    final at = ((average - 1) / 4).clamp(0.0, 1.0);
    final muted = TextStyle(fontSize: 10.5, color: context.eco.textSecondary);
    return Semantics(
      label: 'Quiet level ${average.toStringAsFixed(1)} of 5',
      child: ExcludeSemantics(
        child: Column(
          children: [
            const SizedBox(height: 14),
            // No LayoutBuilder here: the cards sit in an IntrinsicHeight.
            SizedBox(
              height: 18,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Row(
                      children: [
                        for (final c in _colors)
                          Expanded(child: Container(height: 8, color: c)),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment(at * 2 - 1, 0),
                    child: Container(
                      width: 4,
                      height: 18,
                      decoration: BoxDecoration(
                        color: context.eco.textPrimary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Noisy', style: muted),
                Text('Very quiet', style: muted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Share of reviews that picked each tag, most picked first.
class _TagBars extends StatelessWidget {
  const _TagBars({required this.summary});

  final ReviewSummary summary;

  @override
  Widget build(BuildContext context) {
    final total = summary.reviewCount;
    return Column(
      children: [
        for (final (tag, count) in summary.tagCounts.take(4))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 104,
                  child: Text(
                    reviewTagLabel(tag),
                    style: TextStyle(color: context.eco.textPrimary),
                  ),
                ),
                Expanded(
                  child: _Bar(
                    fraction: count / total,
                    color: AppColors.mintGreen,
                  ),
                ),
                SizedBox(
                  width: 42,
                  child: Text(
                    '${(count * 100 / total).round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.eco.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _YourReviewCard extends StatelessWidget {
  const _YourReviewCard({required this.review, required this.onEdit});

  final PlaceReview review;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 14),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: eco.mintSoft, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'YOUR REVIEW',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: eco.accent,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
              ),
            ],
          ),
          ReviewScores(review: review),
          if (review.rating == null) ...[
            const SizedBox(height: 6),
            Text(
              'Add stars to share how your visit was.',
              style: TextStyle(fontSize: 13, color: eco.textSecondary),
            ),
          ],
          if (review.body != null) ...[
            const SizedBox(height: 6),
            Text(review.body!, style: TextStyle(color: eco.textPrimary)),
          ],
          if (review.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            ReviewTagChips(tags: review.tags),
          ],
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color, this.label});

  final double fraction;
  final Color color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: fraction.clamp(0.0, 1.0),
        minHeight: 7,
        color: color,
        backgroundColor: context.eco.surfaceMuted,
      ),
    );
    if (label == null) return bar;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 12,
            child: Text(
              label!,
              style: TextStyle(fontSize: 11.5, color: context.eco.textSecondary),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(child: bar),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.eco.cardBorder),
      ),
      child: child,
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Row(
        children: [
          Icon(Icons.rate_review_outlined, color: context.eco.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: context.eco.textSecondary),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: context.eco.greenInk,
      ),
    );
  }
}
