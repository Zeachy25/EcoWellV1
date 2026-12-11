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

/// "See all": green spaces ranked by ONE thing visitors give after a visit
/// ([PlaceRanking]: Most calming, Quietest, Top rated, Most visited). No
/// weights and no combined score. Places without enough visits or ratings
/// for the chosen ranking are listed apart at the bottom.
class RecommendedScreen extends ConsumerStatefulWidget {
  const RecommendedScreen({
    super.key,
    this.initialRanking = PlaceRanking.calming,
  });

  final PlaceRanking initialRanking;

  @override
  ConsumerState<RecommendedScreen> createState() => _RecommendedScreenState();
}

class _RecommendedScreenState extends ConsumerState<RecommendedScreen> {
  late PlaceRanking _ranking = widget.initialRanking;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final async = ref.watch(recommendedPlacesProvider);
    final position = ref.watch(userPositionProvider).value;
    final all = async.value ?? const <RecommendedPlace>[];
    double? meters(RecommendedPlace p) => distanceTo(p.space, position);
    final shown = rankPlaces(all, _ranking);
    final notEnough = [
      for (final p in all)
        if (!p.rankable(_ranking)) p,
    ]..sort((a, b) => b.countFor(_ranking).compareTo(a.countFor(_ranking)));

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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in PlaceRanking.values)
                    ChoiceChip(
                      label: Text(r.label),
                      selected: r == _ranking,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _ranking = r),
                    ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: eco.mintLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: eco.textPrimary,
                  ),
                  children: [
                    TextSpan(
                      text: '${_ranking.label}: ',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(text: _ranking.explanation),
                  ],
                ),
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
                  'No place has $kMinRankingCount or more '
                  '${_ranking == PlaceRanking.quiet || _ranking == PlaceRanking.rated ? 'ratings' : 'visits'} '
                  'for this yet. Visit and rate places to help others '
                  'find good ones.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: eco.textSecondary),
                ),
              )
            else
              for (var i = 0; i < shown.length; i++)
                _RankedCard(
                  rank: i + 1,
                  place: shown[i],
                  ranking: _ranking,
                  distanceMeters: meters(shown[i]),
                ),
            if (notEnough.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 4),
                child: Text(
                  'NOT ENOUGH DATA YET',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: eco.textSecondary,
                  ),
                ),
              ),
              for (final p in notEnough)
                _NewPlaceRow(place: p, ranking: _ranking),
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
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'How places are ranked',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            const Text(
              'Pick one ranking. Each one uses a single thing visitors '
              'give after a visit, highest first:',
              style: TextStyle(fontSize: 14, height: 1.45),
            ),
            const SizedBox(height: 8),
            for (final r in PlaceRanking.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 14, height: 1.45),
                    children: [
                      TextSpan(
                        text: '• ${r.label}: ',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(text: r.explanation),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            const Text(
              'A place is only ranked once at least $kMinRankingCount visits '
              'or ratings are behind the number, so one visitor cannot put '
              'it on top.',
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
    required this.ranking,
    required this.distanceMeters,
  });

  final int rank;
  final RecommendedPlace place;
  final PlaceRanking ranking;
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
                        ],
                      ),
                      const SizedBox(height: 4),
                      RankingValue(place: place, ranking: ranking),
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

/// A place without enough visits or ratings for the chosen ranking yet.
class _NewPlaceRow extends StatelessWidget {
  const _NewPlaceRow({required this.place, required this.ranking});

  final RecommendedPlace place;
  final PlaceRanking ranking;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final n = place.countFor(ranking);
    final word = switch (ranking) {
      PlaceRanking.quiet || PlaceRanking.rated => n == 1 ? 'rating' : 'ratings',
      _ => n == 1 ? 'visit' : 'visits',
    };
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
                ? (ranking == PlaceRanking.quiet ||
                          ranking == PlaceRanking.rated
                      ? 'Be the first to rate it'
                      : 'No visits yet')
                : '$n $word so far',
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
        ),
      ),
    );
  }
}
