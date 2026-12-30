part of 'home_screen.dart';

/// Bumped by Home's pull-to-refresh: the "Green spaces" list then moves on
/// to its next set of places, as on a new app open.
final _placesRefresh = ValueNotifier<int>(0);

// The nearby green spaces list on Home and its place cards.

class _PlacesSection extends ConsumerStatefulWidget {
  const _PlacesSection({
    this.searchQuery = '',
    this.searchResults = false,
    this.excludeId,
  });

  final String searchQuery;
  final bool searchResults;

  /// Left out of the list (the place already shown as "Nearest green space").
  final String? excludeId;

  @override
  ConsumerState<_PlacesSection> createState() => _PlacesSectionState();
}

class _PlacesSectionState extends ConsumerState<_PlacesSection> {
  final Map<String, PlaceSocial> _placeSocial = {};
  final Set<String> _likingPlaces = {};
  bool _socialLoadFailed = false;

  CommunityRepository get _community => ref.read(communityRepositoryProvider);

  /// Where this app open's set of places starts (see pickHomePlaces).
  int _offset = 0;
  static const _offsetKey = 'home_places_offset';
  static const _shown = 5;

  @override
  void initState() {
    super.initState();
    _loadPlaceSocial();
    if (!widget.searchResults) {
      _nextOffset();
      _placesRefresh.addListener(_nextOffset);
    }
  }

  @override
  void dispose() {
    _placesRefresh.removeListener(_nextOffset);
    super.dispose();
  }

  /// Moves on [_shown] places on each app open (Home stays open behind the
  /// other tabs, so once per launch) and on each pull-to-refresh; saved
  /// for next time.
  Future<void> _nextOffset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_offsetKey) ?? 0;
      await prefs.setInt(_offsetKey, (saved + _shown) % 100000);
      if (mounted) setState(() => _offset = saved);
    } catch (e) {
      logDebug('Home places offset not saved: $e');
    }
  }

  PlaceSocial _socialFor(String placeId) =>
      _placeSocial[placeId] ?? PlaceSocial.none(placeId);

  Future<void> _loadPlaceSocial() async {
    try {
      final cached = await _community.readCachedPlaceSocial();
      if (mounted && cached != null) {
        setState(() {
          _placeSocial
            ..clear()
            ..addAll(cached);
        });
      }
    } catch (e) {
      logDebug('Could not read cached place social data: $e');
    }

    try {
      final social = await _community.fetchPlaceSocial();
      if (!mounted) return;
      setState(() {
        _placeSocial
          ..clear()
          ..addAll(social);
        _socialLoadFailed = false;
      });
    } catch (e) {
      logDebug('Home place social error: $e');
      if (mounted) setState(() => _socialLoadFailed = true);
    }
  }

  Future<void> _savePlaceSocialSnapshot() async {
    try {
      await _community.cachePlaceSocial(
        Map<String, PlaceSocial>.of(_placeSocial),
      );
    } catch (e) {
      logDebug('Could not save place social cache: $e');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  bool _requireOnline() {
    if (ref.read(isOnlineProvider)) return true;
    _showMessage('This needs a connection. You are offline right now.');
    return false;
  }

  Future<void> _toggleLike(String placeId) async {
    if (!_requireOnline() || _likingPlaces.contains(placeId)) return;

    final previous = _socialFor(placeId);
    final liked = !previous.likedByMe;
    setState(() {
      _likingPlaces.add(placeId);
      _placeSocial[placeId] = previous.copyWith(
        likedByMe: liked,
        likeCount: previous.likeCount + (liked ? 1 : -1),
      );
    });

    try {
      await _community.setPlaceLike(placeId, liked);
      await _savePlaceSocialSnapshot();
    } catch (e) {
      logDebug('Home place like error: $e');
      if (mounted) {
        setState(() => _placeSocial[placeId] = previous);
        _showMessage(
          'Could not update this like. Check the Supabase place-social setup.',
        );
      }
    } finally {
      if (mounted) setState(() => _likingPlaces.remove(placeId));
    }
  }

  Future<void> _sharePlace(GreenSpace space) => openShareForPlace(
    context,
    place: space,
    repo: _community,
    onShared: () {
      if (mounted) _showMessage('Shared to your feed.');
    },
  );

  @override
  Widget build(BuildContext context) {
    final spacesAsync = ref.watch(greenSpacesProvider);

    return spacesAsync.when(
      loading: () => Padding(
        padding: _HomeScreenState._pad(context),
        child: const _PlaceSkeleton(),
      ),
      error: (e, _) => Padding(
        padding: _HomeScreenState._pad(context),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.searchResults
                    ? 'We couldn’t load places. Please try again.'
                    : 'Could not load places.',
                style: TextStyle(color: context.eco.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(greenSpacesProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (spaces) {
        final q = widget.searchQuery.trim().toLowerCase();
        final searching = widget.searchResults && q.isNotEmpty;
        // Same matching rule as the Map screen's search.
        final filtered = searching
            ? filterPlaces(spaces, query: q)
            : spaces.where((s) => s.id != widget.excludeId);
        final visited =
            ref.watch(visitedPlaceIdsProvider).value ?? const <String>{};
        final matches = searching
            ? filtered.toList()
            : pickHomePlaces(
                filtered.toList(),
                visited: (s) => visited.contains(s.id),
                offset: _offset,
                count: _shown,
              );

        if (matches.isEmpty) {
          return Padding(
            padding: _HomeScreenState._pad(
              context,
            ).copyWith(top: Responsive.size(context, 24)),
            child: Column(
              children: [
                Icon(
                  searching ? Icons.search_off : Icons.park_outlined,
                  size: 44,
                  color: context.eco.textTertiary,
                ),
                SizedBox(height: Responsive.size(context, 10)),
                Text(
                  searching
                      ? 'No places match “${widget.searchQuery.trim()}”'
                      : 'No green spaces yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: Responsive.fontSize(context, 14),
                    color: context.eco.textPrimary,
                  ),
                ),
                if (searching) ...[
                  SizedBox(height: Responsive.size(context, 4)),
                  Text(
                    'Try a place name, category, or address.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.eco.textSecondary),
                  ),
                ],
              ],
            ),
          );
        }

        final pad = _HomeScreenState._pad(context);
        final children = <Widget>[
          if (searching)
            Padding(
              padding: EdgeInsets.fromLTRB(
                pad.left,
                0,
                pad.right,
                Responsive.size(context, 10),
              ),
              child: Text(
                '${matches.length} ${matches.length == 1 ? 'place' : 'places'} found',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: Responsive.fontSize(context, 13),
                  color: context.eco.textSecondary,
                ),
              ),
            ),
          if (_socialLoadFailed)
            Padding(
              padding: EdgeInsets.fromLTRB(
                pad.left,
                0,
                pad.right,
                Responsive.size(context, 10),
              ),
              child: Text(
                _placeSocial.isNotEmpty
                    ? 'Showing saved like counts. Connect to update them.'
                    : 'Place likes could not load. Check your connection.',
                style: TextStyle(color: context.eco.textSecondary),
              ),
            ),
          for (final s in matches)
            Padding(
              padding: EdgeInsets.only(
                left: pad.left,
                right: pad.right,
                bottom: Responsive.size(context, 16),
              ),
              child: _PlaceCard(
                name: s.name,
                category: s.categoryLabel,
                address: s.address,
                onTap: () => context.push<void>('/location/${s.id}', extra: s),
                quietLabel: s.quietScoreAvg == null
                    ? null
                    : quietLabelFor(s.quietScoreAvg!),
                ratingAvg: s.ratingAvg,
                reviewCount: s.reviewCount,
                imageUrl: s.photoUrl,
                social: _socialFor(s.id),
                liking: _likingPlaces.contains(s.id),
                onLike: () => _toggleLike(s.id),
                onShare: () => _sharePlace(s),
              ),
            ),
          // Only some places fit here: the Map tab lists them all.
          if (!searching && filtered.length > matches.length)
            Padding(
              padding: EdgeInsets.only(left: pad.left, right: pad.right),
              child: Center(
                child: TextButton(
                  onPressed: () =>
                      ref.read(shellTabProvider.notifier).select(2),
                  style: TextButton.styleFrom(
                    foregroundColor: context.glass.accent,
                    minimumSize: const Size(48, 44),
                  ),
                  child: Text('See all ${filtered.length} green spaces'),
                ),
              ),
            ),
        ];
        return Column(children: children);
      },
    );
  }
}

/// Photo first, so the place sells itself. The quiet level sits on the
/// photo; below are the name, the address, the overall stars with the number
/// of reviews (opens the place page) and the heart and share buttons.
class _PlaceCard extends StatelessWidget {
  final String name;
  final String category;
  final String? address;
  final VoidCallback onTap;
  final String? quietLabel;
  final double? ratingAvg;
  final int reviewCount;
  final String? imageUrl;
  final PlaceSocial social;
  final bool liking;
  final VoidCallback onLike;
  final VoidCallback onShare;
  const _PlaceCard({
    required this.name,
    required this.category,
    required this.onTap,
    required this.social,
    required this.liking,
    required this.onLike,
    required this.onShare,
    this.address,
    this.quietLabel,
    this.ratingAvg,
    this.reviewCount = 0,
    this.imageUrl,
  });

  Widget _fallback() => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF8CE0C7), Color(0xFF2E7D8B)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
    child: const Center(
      child: Icon(Icons.park, color: Colors.white70, size: 48),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final addr = address?.trim() ?? '';
    final subtitle = addr.isEmpty ? category : '$category · $addr';

    return GestureDetector(
      onTap: onTap,
      // Liquid Glass: see-through card with a thin light border.
      child: Container(
        decoration: BoxDecoration(
          color: g.fill,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: g.border),
          boxShadow: g.shadow == null ? null : [g.shadow!],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: Responsive.size(context, 176),
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  imageUrl == null
                      ? _fallback()
                      : CachedNetworkImage(
                          // Cached, so the places list still has photos offline.
                          imageUrl: imageUrl!,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => _fallback(),
                          errorWidget: (context, url, error) => _fallback(),
                        ),
                  // The photo fades into the dark card.
                  if (g.isDark)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.55, 1],
                          colors: [Color(0x00071410), Color(0x8C071410)],
                        ),
                      ),
                    ),
                  if (quietLabel != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Semantics(
                        label: 'Quiet level: $quietLabel',
                        child: ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: g.isDark
                                  ? const Color(0x38FFFFFF)
                                  : const Color(0xD1FFFFFF),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: g.isDark
                                    ? const Color(0x59FFFFFF)
                                    : Colors.white,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.volume_mute_outlined,
                                  color: g.accent,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  quietLabel!,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: g.text,
                                    fontSize: Responsive.fontSize(context, 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.size(context, 14),
                Responsive.size(context, 12),
                Responsive.size(context, 14),
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: Responsive.fontSize(context, 16),
                      color: context.eco.textPrimary,
                    ),
                  ),
                  SizedBox(height: Responsive.size(context, 3)),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        color: g.accent,
                        size: 15,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.eco.textSecondary,
                            fontSize: Responsive.fontSize(context, 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              margin: EdgeInsets.only(top: Responsive.size(context, 8)),
              padding: EdgeInsets.fromLTRB(
                Responsive.size(context, 6),
                Responsive.size(context, 2),
                Responsive.size(context, 8),
                Responsive.size(context, 4),
              ),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: g.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ReviewSummaryButton(
                      ratingAvg: ratingAvg,
                      reviewCount: reviewCount,
                      onTap: onTap,
                    ),
                  ),
                  _CardAction(
                    tooltip: social.likedByMe ? 'Unlike place' : 'Like place',
                    onPressed: liking ? null : onLike,
                    count: social.likeCount,
                    icon: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: Icon(
                        social.likedByMe
                            ? Icons.favorite
                            : Icons.favorite_border,
                        key: ValueKey(social.likedByMe),
                        color: social.likedByMe
                            ? (g.isDark
                                  ? const Color(0xFFFF7A8A)
                                  : const Color(0xFFE0566F))
                            : g.textSecondary,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Share place',
                    onPressed: onShare,
                    style: IconButton.styleFrom(
                      backgroundColor: g.chipFill,
                    ),
                    icon: Icon(
                      Icons.share_outlined,
                      color: g.textSecondary,
                      size: 19,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "★ 4.5 · 12 reviews" (gold star = overall experience), or
/// "No reviews yet". Opens the place page, where the reviews are.
class _ReviewSummaryButton extends StatelessWidget {
  const _ReviewSummaryButton({
    required this.ratingAvg,
    required this.reviewCount,
    required this.onTap,
  });

  final double? ratingAvg;
  final int reviewCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasReviews = reviewCount > 0;
    final size = Responsive.fontSize(context, 13.5);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: hasReviews ? onTap : null,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: context.eco.textPrimary,
          disabledForegroundColor: context.eco.textSecondary,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.star_rounded,
              size: 18,
              color: hasReviews && ratingAvg != null
                  ? AppColors.amberRating
                  : context.eco.cardBorder,
            ),
            const SizedBox(width: 4),
            if (!hasReviews)
              Text('No reviews yet', style: TextStyle(fontSize: size))
            else ...[
              if (ratingAvg != null)
                Text(
                  '${ratingAvg!.toStringAsFixed(1)} · ',
                  style: TextStyle(
                    fontSize: size,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              Text(
                reviewCountLabel(reviewCount),
                style: TextStyle(
                  fontSize: size,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final int count;
  final Widget icon;
  const _CardAction({
    required this.tooltip,
    required this.onPressed,
    required this.count,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: Text('$count'),
        style: TextButton.styleFrom(
          foregroundColor: context.glass.text,
          backgroundColor: context.glass.chipFill,
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}


/// "Recommended for you": a row of photo cards, ranked by ONE thing
/// visitors give after a visit (chips: Most calming, Quietest, Top rated,
/// Most visited). No combined score. Hidden until some place has enough
/// visits or ratings for any ranking.
class _RecommendedSection extends ConsumerStatefulWidget {
  const _RecommendedSection({required this.position});

  final Position? position;

  @override
  ConsumerState<_RecommendedSection> createState() =>
      _RecommendedSectionState();
}

class _RecommendedSectionState extends ConsumerState<_RecommendedSection> {
  PlaceRanking _ranking = PlaceRanking.calming;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(recommendedPlacesProvider).value ?? const [];
    final anyRanked = PlaceRanking.values.any(
      (r) => all.any((p) => p.rankable(r)),
    );
    if (!anyRanked) return const SizedBox.shrink();
    final places = rankPlaces(all, _ranking).take(8).toList();
    final g = context.glass;
    final pad = Responsive.size(context, 16);
    return Padding(
      padding: EdgeInsets.only(bottom: Responsive.size(context, 12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 10, 4, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _GlassHeading(
                    'Recommended for you',
                    subtitle: _ranking.subtitle,
                  ),
                ),
                TextButton(
                  onPressed: () => context.push<void>(
                    '/recommended',
                    extra: _ranking,
                  ),
                  style: TextButton.styleFrom(foregroundColor: g.accent),
                  child: const Text('See all'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: PlaceRanking.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final r = PlaceRanking.values[i];
                return _RankingChip(
                  label: r.label,
                  selected: r == _ranking,
                  onTap: () => setState(() => _ranking = r),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          if (places.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 8),
              child: Text(
                'No place has $kMinRankingCount or more '
                '${_ranking == PlaceRanking.quiet || _ranking == PlaceRanking.rated ? 'ratings' : 'visits'} '
                'for this yet.',
                style: TextStyle(fontSize: 13, color: g.textSecondary),
              ),
            )
          else
            SizedBox(
              height: 212,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad),
                itemCount: places.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => RecommendedCard(
                  place: places[i],
                  glass: true,
                  ranking: _ranking,
                  rank: i + 1,
                  badge: i < 3,
                  distanceMeters: distanceTo(places[i].space, widget.position),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One ranking choice on Home (frosted; filled when selected).
class _RankingChip extends StatelessWidget {
  const _RankingChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? g.accent : g.chipFill,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? g.accent : g.border),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? g.onAccent : g.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}