part of 'home_screen.dart';

// The nearby green spaces list on Home and its place cards.

class _PlacesSection extends ConsumerStatefulWidget {
  const _PlacesSection({this.searchQuery = '', this.searchResults = false});

  final String searchQuery;
  final bool searchResults;

  @override
  ConsumerState<_PlacesSection> createState() => _PlacesSectionState();
}

class _PlacesSectionState extends ConsumerState<_PlacesSection> {
  final Map<String, PlaceSocial> _placeSocial = {};
  final Set<String> _likingPlaces = {};
  bool _socialLoadFailed = false;

  CommunityRepository get _community => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _loadPlaceSocial();
  }

  PlaceSocial _socialFor(String placeId) =>
      _placeSocial[placeId] ??
      PlaceSocial(
        placeId: placeId,
        likeCount: 0,
        commentCount: 0,
        likedByMe: false,
      );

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

  void _openComments(String placeId) {
    if (!_requireOnline()) return;
    showPlaceCommentsSheet(
      context,
      placeId: placeId,
      onCountChanged: (count) {
        if (!mounted) return;
        setState(() {
          _placeSocial[placeId] = _socialFor(
            placeId,
          ).copyWith(commentCount: count);
        });
        unawaited(_savePlaceSocialSnapshot());
      },
    );
  }

  Future<void> _sharePlace(GreenSpace space) async {
    await showPlaceShareSheet(
      context,
      place: space,
      onShareToFeed: (caption) async {
        await _community.sharePlaceToFeed(placeId: space.id, caption: caption);
        if (mounted) _showMessage('Shared to your feed.');
      },
    );
  }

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
                style: const TextStyle(color: AppColors.textSecondary),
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
        final filtered = spaces.where((space) {
          if (!searching) return true;
          return space.name.toLowerCase().contains(q) ||
              space.categoryLabel.toLowerCase().contains(q) ||
              (space.address?.toLowerCase().contains(q) ?? false) ||
              (space.description?.toLowerCase().contains(q) ?? false);
        });
        final matches = searching
            ? filtered.toList()
            : filtered.take(5).toList();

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
                  color: AppColors.textTertiary,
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
                    color: AppColors.textPrimary,
                  ),
                ),
                if (searching) ...[
                  SizedBox(height: Responsive.size(context, 4)),
                  const Text(
                    'Try a place name, category, or address.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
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
                  color: AppColors.textSecondary,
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
                    ? 'Showing saved like and comment counts. Connect to update them.'
                    : 'Location likes and comments could not load. Check your connection and Supabase setup.',
                style: const TextStyle(color: AppColors.textSecondary),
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
                rating: s.quietRatingCount > 0
                    ? s.quietScoreAvg?.toStringAsFixed(1)
                    : null,
                imageUrl: s.photoUrl,
                social: _socialFor(s.id),
                liking: _likingPlaces.contains(s.id),
                onLike: () => _toggleLike(s.id),
                onComments: () => _openComments(s.id),
                onShare: () => _sharePlace(s),
              ),
            ),
        ];
        return Column(children: children);
      },
    );
  }
}

/// Photo first, so the place sells itself. The quiet score sits on the photo,
/// the name and category sit below it, and the actions line up on the left.
class _PlaceCard extends StatelessWidget {
  final String name;
  final String category;
  final String? address;
  final VoidCallback onTap;
  final String? rating;
  final String? imageUrl;
  final PlaceSocial social;
  final bool liking;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  const _PlaceCard({
    required this.name,
    required this.category,
    required this.onTap,
    required this.social,
    required this.liking,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    this.address,
    this.rating,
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
    final addr = address?.trim() ?? '';
    final subtitle = addr.isEmpty ? category : '$category · $addr';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF143D2B).withValues(alpha: 0.07),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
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
                  if (rating != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Semantics(
                        label: 'Quiet score $rating',
                        child: ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: AppColors.amberRating,
                                  size: 16,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  rating!,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                    fontSize: Responsive.fontSize(context, 12),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Quiet Score',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: Responsive.fontSize(
                                      context,
                                      10.5,
                                    ),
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
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: Responsive.size(context, 3)),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        color: AppColors.primaryGreen,
                        size: 15,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: Responsive.fontSize(context, 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: Responsive.size(context, 6),
                vertical: Responsive.size(context, 4),
              ),
              child: Row(
                children: [
                  // Three equal slots: heart left, comment centered, share right.
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _CardAction(
                        tooltip: social.likedByMe
                            ? 'Unlike place'
                            : 'Like place',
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
                            color: Colors.red,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.center,
                      child: _CardAction(
                        tooltip: 'Comments',
                        onPressed: onComments,
                        count: social.commentCount,
                        icon: const Icon(
                          Icons.chat_bubble_outline,
                          color: AppColors.forestDark,
                          size: 21,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: 'Share place',
                        onPressed: onShare,
                        icon: const Icon(
                          Icons.share_outlined,
                          color: AppColors.forestDark,
                          size: 21,
                        ),
                      ),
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
          foregroundColor: AppColors.textPrimary,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
