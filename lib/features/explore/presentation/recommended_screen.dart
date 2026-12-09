import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../home/domain/home_glass_data.dart' show distanceTo;
import '../../map/data/map_providers.dart';
import '../data/recommended_places_repository.dart';
import '../domain/recommended_place.dart';
import 'recommended_widgets.dart';

/// "See all": every recommended green space, ranked by the Good place score
/// (how visitors felt, ratings, quiet), with filters. Places without enough
/// visits and reviews are listed apart at the bottom.
class RecommendedScreen extends ConsumerStatefulWidget {
  const RecommendedScreen({super.key});

  @override
  ConsumerState<RecommendedScreen> createState() => _RecommendedScreenState();
}

class _RecommendedScreenState extends ConsumerState<RecommendedScreen> {
  RecommendedFilter _filter = RecommendedFilter.all;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final async = ref.watch(recommendedPlacesProvider);
    final position = ref.watch(userPositionProvider).value;
    final all = async.value ?? const <RecommendedPlace>[];
    double? meters(RecommendedPlace p) => distanceTo(p.space, position);
    final ranked = topRated(all);
    final shown = filterRecommended(
      ranked,
      _filter,
      distanceKm: position == null
          ? null
          : (p) => (meters(p) ?? double.infinity) / 1000,
    );
    final notEnough = [
      for (final p in all)
        if (!p.enough) p,
    ];

    return Scaffold(
      backgroundColor: eco.background,
      appBar: AppBar(
        title: const Text('Recommended'),
        actions: [
          IconButton(
            tooltip: 'How places are ranked',
            icon: const Icon(Icons.info_outline),
            onPressed: () => _explain(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(recommendedPlacesProvider.future),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: eco.mintLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 13, color: eco.textPrimary),
                  children: const [
                    TextSpan(text: 'Ranked by '),
                    TextSpan(
                      text: 'how visitors felt',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(
                      text: ', ratings and quiet, not by how busy a place is.',
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                children: [
                  for (final f in RecommendedFilter.values)
                    if (f != RecommendedFilter.nearMe || position != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(f.label),
                          selected: f == _filter,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                ],
              ),
            ),
            if (async.isLoading && all.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 8),
                child: Text(
                  ranked.isEmpty
                      ? 'No recommendations yet. Places are recommended once '
                            'visitors have checked in and reviewed them.'
                      : 'No places match this filter yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: eco.textSecondary),
                ),
              )
            else
              for (var i = 0; i < shown.length; i++)
                _RankedCard(
                  rank: i + 1,
                  place: shown[i],
                  distanceMeters: meters(shown[i]),
                ),
            if (notEnough.isNotEmpty && _filter == RecommendedFilter.all) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 4),
                child: Text(
                  'NOT ENOUGH RATINGS YET',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: eco.textSecondary,
                  ),
                ),
              ),
              for (final p in notEnough) _NewPlaceRow(place: p),
            ],
          ],
        ),
      ),
    );
  }

  void _explain(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How places are ranked',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 10),
            Text(
              'Each green space gets a score from 0 to 100:\n'
              '• 40% how much visitors\' stress went down\n'
              '• 25% star rating\n'
              '• 20% how quiet it is\n'
              '• 15% good things reviews mention (shade, clean, benches...)\n\n'
              'How busy a place is does not raise its score. A place needs '
              'at least 3 visits and reviews before it is recommended, so '
              'one review cannot put it on top.',
              style: TextStyle(fontSize: 14, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankedCard extends StatelessWidget {
  const _RankedCard({
    required this.rank,
    required this.place,
    required this.distanceMeters,
  });

  final int rank;
  final RecommendedPlace place;
  final double? distanceMeters;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final s = place.space;
    final meta = [
      if (distanceMeters != null) formatDistance(distanceMeters!),
      if ((s.category ?? '').isNotEmpty) s.category!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: eco.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: eco.cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPlace(context, s),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: PlacePhoto(space: s, width: 96, height: 96),
                    ),
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$rank',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryGreen,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              s.name,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: eco.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${place.score} · ${place.scoreLabel}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      RecommendedReason(place: place),
                      if (place.topTags.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final t in place.topTags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: eco.mintLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  reviewTagLabels[t] ?? t,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primaryGreen,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          meta,
                          style: TextStyle(
                            fontSize: 12,
                            color: eco.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A place without enough visits and reviews yet.
class _NewPlaceRow extends StatelessWidget {
  const _NewPlaceRow({required this.place});

  final RecommendedPlace place;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final n = place.visitCount + place.reviewCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: eco.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: eco.cardBorder),
        ),
        child: ListTile(
          onTap: () => openPlace(context, place.space),
          title: Text(
            place.space.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          trailing: Text(
            n == 0
                ? 'Be the first to rate it'
                : '$n ${n == 1 ? 'rating' : 'ratings'} so far',
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
        ),
      ),
    );
  }
}
