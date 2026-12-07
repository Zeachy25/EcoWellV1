import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../../map/data/map_providers.dart';
import '../../map/presentation/map_helpers.dart';
import '../../map/presentation/place_photo_marker.dart';
import '../../shell/presentation/main_shell.dart';

/// "Trending green spaces this week" on Explore: the places with the most
/// completed visits in the last 7 days, with the average stress drop.
/// Hidden when nothing was visited (or the list cannot load and nothing
/// is saved), so the feed never shows an empty box.
class TrendingPlacesSection extends ConsumerStatefulWidget {
  const TrendingPlacesSection({super.key});

  @override
  ConsumerState<TrendingPlacesSection> createState() =>
      _TrendingPlacesSectionState();
}

class _TrendingPlacesSectionState extends ConsumerState<TrendingPlacesSection> {
  List<TrendingPlace>? _places;
  bool _loading = true;

  /// Which list is shown: this week, else this month, else places to try
  /// (so the row never just disappears when nobody visited lately).
  _TrendingSpan _span = _TrendingSpan.week;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(communityRepositoryProvider);
    var span = _TrendingSpan.week;
    var list = const <TrendingPlace>[];
    try {
      list = await repo.fetchTrendingPlaces();
      if (list.isEmpty) {
        span = _TrendingSpan.month;
        list = await repo.fetchTrendingPlaces(days: 30);
      }
    } catch (e) {
      logDebug('Trending places error: $e');
    }
    if (list.isEmpty) {
      span = _TrendingSpan.toTry;
      list = await _placesToTry();
    }
    if (!mounted) return;
    setState(() {
      _places = list;
      _span = span;
      _loading = false;
    });
  }

  /// No visits logged lately: the quietest places, then by name.
  Future<List<TrendingPlace>> _placesToTry() async {
    try {
      final spaces = await ref.read(greenSpacesProvider.future);
      final sorted = [...spaces]
        ..sort((a, b) {
          final q = (b.quietScoreAvg ?? -1).compareTo(a.quietScoreAvg ?? -1);
          return q != 0 ? q : a.name.compareTo(b.name);
        });
      return [
        for (final g in sorted.take(10))
          TrendingPlace(space: g, visitCount: 0, visitorCount: 0),
      ];
    } catch (e) {
      logDebug('Places to try error: $e');
      return const [];
    }
  }

  /// "See all" opens the Map tab, which lists every green space.
  void _seeAll() => ref.read(shellTabProvider.notifier).select(2);

  @override
  Widget build(BuildContext context) {
    final places = _places ?? const <TrendingPlace>[];
    if (!_loading && places.isEmpty) return const SizedBox.shrink();
    final eco = context.eco;

    return Container(
      color: eco.surfaceMuted,
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _span.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                      if (_span.note != null && !_loading)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            _span.note!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: eco.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton(onPressed: _seeAll, child: const Text('See all')),
              ],
            ),
          ),
          SizedBox(
            height: 212,
            child: _loading
                ? ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    physics: const NeverScrollableScrollPhysics(),
                    children: const [
                      _CardSkeleton(),
                      SizedBox(width: 12),
                      _CardSkeleton(),
                    ],
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: places.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => _TrendingCard(
                      place: places[i],
                      onOpen: () => context.push<void>(
                        '/location/${places[i].space.id}',
                        extra: places[i].space,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

enum _TrendingSpan {
  week('Trending green spaces this week', null),
  month(
    'Trending green spaces this month',
    'No visits logged this week yet.',
  ),
  toTry('Green spaces to try', 'No visits logged lately. Be the first!');

  const _TrendingSpan(this.title, this.note);
  final String title;
  final String? note;
}

/// "14 visits · avg stress ↓2.1" (the stress part only when known).
/// Places nobody visited lately show their Quiet Score or type instead.
String trendingSubtitle(TrendingPlace p) {
  if (p.visitCount == 0) {
    final q = p.space.quietScoreAvg;
    if (q != null && p.space.quietRatingCount > 0) {
      return 'Quiet Score ${q.toStringAsFixed(1)}';
    }
    return p.space.category ?? 'Green space';
  }
  final visits = '${p.visitCount} ${p.visitCount == 1 ? 'visit' : 'visits'}';
  final r = p.avgReduction;
  if (r == null) return visits;
  final value = r.abs().toStringAsFixed(1);
  if (r > 0) return '$visits · avg stress ↓$value';
  if (r < 0) return '$visits · avg stress ↑$value';
  return '$visits · stress unchanged';
}

class _TrendingCard extends StatelessWidget {
  const _TrendingCard({required this.place, required this.onOpen});

  final TrendingPlace place;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final s = place.space;
    final url = placePhotoUrl(s);
    Widget fallback() => Container(
      color: eco.mintLight,
      alignment: Alignment.center,
      child: Icon(categoryIcon(s.category), color: AppColors.primaryGreen),
    );

    return SizedBox(
      width: 180,
      child: Material(
        color: eco.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: eco.cardBorder),
        ),
        child: InkWell(
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 84,
                width: double.infinity,
                child: url == null
                    ? fallback()
                    : CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => fallback(),
                        errorWidget: (_, _, _) => fallback(),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: eco.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trendingSubtitle(place),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: eco.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 36,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 36),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: onOpen,
                        child: const Text('View place'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.eco.cardBorder),
      ),
    );
  }
}
