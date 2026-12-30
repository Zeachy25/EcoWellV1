import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../data/recommended_places_repository.dart';
import '../domain/recommended_place.dart';
import 'recommended_widgets.dart';
import 'trending_places_section.dart' show trendingSubtitle;

/// The two place lists on Explore, like Google Maps: "Top rated" (highest
/// star rating from visitors) and "Trending" (most visited lately). Busy
/// and good are kept apart on purpose.
enum PlaceList {
  top('Top rated', Icons.emoji_events_outlined,
      'Highest star ratings from visitors.'),
  trending('Trending', Icons.local_fire_department_outlined,
      'Most visited lately. Busy does not always mean calm.');

  const PlaceList(this.label, this.icon, this.note);
  final String label;
  final IconData icon;
  final String note;
}

class GreenSpacesSection extends ConsumerStatefulWidget {
  const GreenSpacesSection({super.key});

  @override
  ConsumerState<GreenSpacesSection> createState() => _GreenSpacesSectionState();
}

class _GreenSpacesSectionState extends ConsumerState<GreenSpacesSection> {
  PlaceList _list = PlaceList.top;
  List<TrendingPlace>? _trending;
  bool _trendingMonth = false;

  Future<void> _loadTrending() async {
    final repo = ref.read(communityRepositoryProvider);
    var list = const <TrendingPlace>[];
    var month = false;
    try {
      list = await repo.fetchTrendingPlaces();
      if (list.isEmpty) {
        month = true;
        list = await repo.fetchTrendingPlaces(days: 30);
      }
    } catch (e) {
      logDebug('Trending places error: $e');
    }
    if (!mounted) return;
    setState(() {
      _trending = list;
      _trendingMonth = month;
    });
  }

  void _select(PlaceList list) {
    setState(() => _list = list);
    if (list == PlaceList.trending && _trending == null) _loadTrending();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final async = ref.watch(recommendedPlacesProvider);
    final all = async.value ?? const <RecommendedPlace>[];

    final Widget row;
    switch (_list) {
      case PlaceList.top:
        final places = rankPlaces(all, PlaceRanking.rated);
        row = async.isLoading && all.isEmpty
            ? const _Loading()
            : places.isEmpty
            ? const _Empty(
                'Not enough ratings yet. Visit and review places to help '
                'others find good ones.',
              )
            : _Row(
                count: places.length,
                builder: (i) => RecommendedCard(
                  place: places[i],
                  width: 168,
                  photoHeight: 104,
                  badge: i < 3,
                  ranking: PlaceRanking.rated,
                  rank: i + 1,
                ),
              );
      case PlaceList.trending:
        final trending = _trending;
        row = trending == null
            ? const _Loading()
            : trending.isEmpty
            ? const _Empty('No visits logged lately. Be the first!')
            : _Row(
                count: trending.length,
                builder: (i) => _TrendingCard(place: trending[i]),
              );
    }

    final note = _list == PlaceList.trending && _trendingMonth
        ? 'Most visited this month (no visits this week yet).'
        : _list.note;

    return Container(
      color: eco.surfaceMuted,
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Green spaces',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push<void>(
                    '/recommended',
                    extra: _list == PlaceList.top
                        ? PlaceRanking.rated
                        : PlaceRanking.visited,
                  ),
                  child: const Text('See all'),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final l in PlaceList.values) ...[
                  _Chip(
                    list: l,
                    selected: l == _list,
                    onTap: () => _select(l),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              note,
              style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
            ),
          ),
          row,
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.list, required this.selected, required this.onTap});

  final PlaceList list;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final fg = selected ? Colors.white : eco.textPrimary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.primaryGreen : eco.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColors.primaryGreen : eco.cardBorder,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  list.icon,
                  size: 16,
                  color: selected ? Colors.white : AppColors.primaryGreen,
                ),
                const SizedBox(width: 5),
                Text(
                  list.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

class _Row extends StatelessWidget {
  const _Row({required this.count, required this.builder});

  final int count;
  final Widget Function(int) builder;

  // The row takes its height from the cards instead of a fixed 196 px, so
  // a larger system font size can't make them overflow. The lists are
  // short, so building every card at once is fine.
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          builder(i),
        ],
      ],
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget box() => Container(
      width: 168,
      height: 180,
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: eco.cardBorder),
      ),
    );
    return SizedBox(
      height: 196,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [box(), const SizedBox(width: 10), box()],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      width: double.infinity,
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Text(text, style: TextStyle(color: eco.textSecondary)),
    );
  }
}

/// A most-visited place: photo, name and "14 visits · avg stress ↓2.1".
class _TrendingCard extends StatelessWidget {
  const _TrendingCard({required this.place});

  final TrendingPlace place;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final s = place.space;
    return SizedBox(
      width: 168,
      child: Material(
        color: eco.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: eco.cardBorder),
        ),
        child: InkWell(
          onTap: () => openPlace(context, s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlacePhoto(space: s, height: 104, width: 168),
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
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: eco.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trendingSubtitle(place),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: eco.textSecondary),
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