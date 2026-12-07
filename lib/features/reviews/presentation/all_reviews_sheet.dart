import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../data/review_repository.dart';
import '../domain/place_review.dart';
import 'review_widgets.dart';

/// Every review of a place, newest first, 20 at a time.
Future<void> showAllReviewsSheet(
  BuildContext context, {
  required String placeId,
  required String placeName,
}) {
  return showEcoSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      builder: (context, controller) => _AllReviews(
        placeId: placeId,
        placeName: placeName,
        controller: controller,
      ),
    ),
  );
}

class _AllReviews extends ConsumerStatefulWidget {
  const _AllReviews({
    required this.placeId,
    required this.placeName,
    required this.controller,
  });

  final String placeId;
  final String placeName;
  final ScrollController controller;

  @override
  ConsumerState<_AllReviews> createState() => _AllReviewsState();
}

class _AllReviewsState extends ConsumerState<_AllReviews> {
  static const _pageSize = 20;

  final List<PlaceReview> _reviews = [];
  bool _loading = true;
  bool _failed = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  void _loadMore() {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _fetch();
  }

  Future<void> _fetch() async {
    final repo = ref.read(reviewRepositoryProvider);
    try {
      final page = await repo.fetchReviews(
        widget.placeId,
        limit: _pageSize,
        before: _reviews.isEmpty ? null : _reviews.last.updatedAt,
      );
      if (!mounted) return;
      setState(() {
        _reviews.addAll(page);
        _hasMore = page.length == _pageSize;
        _loading = false;
      });
    } catch (e) {
      logDebug('All reviews error: $e');
      final cached = _reviews.isEmpty
          ? await repo.readCachedReviews(widget.placeId)
          : null;
      if (!mounted) return;
      setState(() {
        if (cached != null) {
          _reviews.addAll(cached);
          _hasMore = false;
        } else {
          _failed = true;
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(
          'Reviews of ${widget.placeName}',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: context.eco.greenInk,
          ),
        ),
        const SizedBox(height: 4),
        for (final r in _reviews) ReviewTile(review: r),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: CommentsSkeleton(),
          )
        else if (_failed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Reviews could not be loaded.',
                    style: TextStyle(color: context.eco.textSecondary),
                  ),
                ),
                TextButton(onPressed: _loadMore, child: const Text('Retry')),
              ],
            ),
          )
        else if (_reviews.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No reviews yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.eco.textSecondary),
            ),
          )
        else if (_hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: _loadMore,
              child: const Text('Load more'),
            ),
          ),
      ],
    );
  }
}
