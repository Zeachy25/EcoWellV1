import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/full_screen_image_viewer.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../../community/presentation/share_sheet.dart';
import '../../reviews/domain/place_review.dart';
import '../../reviews/presentation/place_reviews_section.dart';
import '../../tutorial/data/tutorial_storage.dart';
import '../../tutorial/presentation/ai_guide.dart';
import '../domain/geo_utils.dart';
import '../domain/green_space.dart';

class LocationDetailsView extends ConsumerStatefulWidget {
  const LocationDetailsView({
    super.key,
    required this.space,
    this.scrollController,
  });

  final GreenSpace space;
  final ScrollController? scrollController;

  @override
  ConsumerState<LocationDetailsView> createState() =>
      _LocationDetailsViewState();
}

class _LocationDetailsViewState extends ConsumerState<LocationDetailsView> {
  Map<String, PlaceSocial> _allSocial = {};
  bool _socialFailed = false;
  bool _liking = false;
  bool _checkingLocation = false;

  /// Replaced to reload the reviews after a visit.
  Key _reviewsKey = UniqueKey();

  /// The Check in button, highlighted by the first-time tip.
  final _checkInKey = GlobalKey();

  CommunityRepository get _community => ref.read(communityRepositoryProvider);

  PlaceSocial get _social =>
      _allSocial[widget.space.id] ?? PlaceSocial.none(widget.space.id);

  @override
  void initState() {
    super.initState();
    _loadSocial();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowTip());
  }

  /// The first place a user opens: EcoWell AI points at Check in.
  Future<void> _maybeShowTip() async {
    if (await TutorialStorage.isDone(TutorialStorage.placeTip)) return;
    // Let the sheet or page finish opening, then bring the button into view.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    // The user may already be scrolling or flinging the page: wait until
    // it stops, or ensureVisible below is cut short and the button ends up
    // somewhere else than where the tip first measured it.
    await _waitForScrollToStop();
    final target = _checkInKey.currentContext;
    if (!mounted || target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      alignment: 0.7,
      duration: const Duration(milliseconds: 300),
    );
    if (!mounted) return;
    // A drag during ensureVisible: wait for that to settle too.
    await _waitForScrollToStop();
    if (!mounted) return;
    // Seen only once it really shows (not when the page closed first).
    await TutorialStorage.markDone(TutorialStorage.placeTip);
    if (!mounted) return;
    await AiGuide.tip(
      context,
      target: _checkInKey,
      text:
          "Tap **Check in to review** when you're here. If you're already at "
          "this place, your visit starts. If not, I'll give you directions "
          'first.',
    );
  }

  /// Waits (at most 3 seconds) until the list holding Check in is not
  /// scrolling.
  Future<void> _waitForScrollToStop() async {
    final target = _checkInKey.currentContext;
    if (target == null || !target.mounted) return;
    final position = Scrollable.maybeOf(target)?.position;
    if (position == null) return;
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (mounted &&
        position.isScrollingNotifier.value &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _loadSocial() async {
    try {
      final cached = await _community.readCachedPlaceSocial();
      if (mounted && cached != null) {
        setState(() => _allSocial = cached);
      }
    } catch (e) {
      logDebug('Could not read cached location social data: $e');
    }

    try {
      final social = await _community.fetchPlaceSocial();
      if (!mounted) return;
      setState(() {
        _allSocial = social;
        _socialFailed = false;
      });
    } catch (e) {
      logDebug('Location detail social error: $e');
      if (mounted) setState(() => _socialFailed = true);
    }
  }

  void _showConnectionMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('This needs a connection. You are offline right now.'),
      ),
    );
  }

  Future<void> _toggleLike() async {
    if (!ref.read(isOnlineProvider)) {
      _showConnectionMessage();
      return;
    }
    if (_liking) return;

    final previous = _social;
    final liked = !previous.likedByMe;
    setState(() {
      _liking = true;
      _allSocial[widget.space.id] = previous.copyWith(
        likedByMe: liked,
        likeCount: previous.likeCount + (liked ? 1 : -1),
      );
    });
    try {
      await _community.setPlaceLike(widget.space.id, liked);
      await _community.cachePlaceSocial(_allSocial);
    } catch (e) {
      logDebug('Location detail like error: $e');
      if (mounted) {
        setState(() => _allSocial[widget.space.id] = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update this like.')),
        );
      }
    } finally {
      if (mounted) setState(() => _liking = false);
    }
  }

  Future<void> _share() => openShareForPlace(
    context,
    place: widget.space,
    repo: _community,
    onShared: () {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Shared to your feed.')));
    },
  );

  Future<void> _startCheckIn() async {
    if (_checkingLocation) return;
    setState(() => _checkingLocation = true);
    final position = await LocationService.currentPosition();
    if (!mounted) return;
    setState(() => _checkingLocation = false);

    if (position == null) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Location unavailable'),
          content: const Text(
            'Turn on location and allow EcoWell to access it so we can check '
            'whether you have arrived.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
      if (retry == true && mounted) await _startCheckIn();
      return;
    }

    if (!mounted) return;
    if (isInsideGeofence(position, widget.space)) {
      await context.push<void>('/visit', extra: widget.space);
    } else {
      await context.push<void>(
        '/navigate?manualCheckIn=true',
        extra: widget.space,
      );
    }
    // Back from the visit: show the review that may have been posted.
    if (mounted) setState(() => _reviewsKey = UniqueKey());
  }

  Widget _heroFallback(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: context.isDarkMode
          ? LinearGradient(
              colors: [context.eco.mintSoft, context.eco.mintLight],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            )
          : AppColors.heroCardGradient,
    ),
    child: Center(
      child: Icon(Icons.park_outlined, size: 56, color: Colors.white),
    ),
  );

  void _openPhoto(String photoUrl) {
    Navigator.of(context, rootNavigator: true).push(
      FullScreenImageViewer.route(
        imageUrls: [photoUrl],
        initialIndex: 0,
        heroTagPrefix: 'place_${widget.space.id}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    final address = space.address?.trim();
    final photoUrl = space.photoUrl?.trim();
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;

    return ListView(
      controller: widget.scrollController,
      // The app draws behind Android's navigation buttons, so add their
      // height or the Check in button ends up under them.
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        32 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        Semantics(
          button: hasPhoto,
          label: hasPhoto ? 'View location photo' : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: hasPhoto ? () => _openPhoto(photoUrl) : null,
            child: _LocationHero(
              space: space,
              showPhotoHint: hasPhoto,
              image: hasPhoto
                  ? Hero(
                      tag: 'place_${space.id}_0',
                      child: CachedNetworkImage(
                        imageUrl: photoUrl,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => const Skeleton(
                          height: 220,
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                        ),
                        errorWidget: (_, _, _) => _heroFallback(context),
                      ),
                    )
                  : _heroFallback(context),
            ),
          ),
        ),
        const SizedBox(height: 6),
        _ActionsRow(
          space: space,
          social: _social,
          liking: _liking,
          socialFailed: _socialFailed,
          onLike: _toggleLike,
          onShare: _share,
        ),
        const SizedBox(height: 10),
        PlaceReviewsSection(key: _reviewsKey, space: space),
        const SizedBox(height: 22),
        KeyedSubtree(
          key: _checkInKey,
          child: _CheckInButton(
            checking: _checkingLocation,
            onPressed: _startCheckIn,
          ),
        ),
        const SizedBox(height: 22),
        _InfoCard(
          category: space.categoryLabel,
          address: address == null || address.isEmpty ? null : address,
          description: space.description,
          latitude: space.lat,
          longitude: space.lng,
        ),
      ],
    );
  }
}

/// "★ 4.5 · 12 reviews · Quiet" with the heart and share buttons.
class _ActionsRow extends StatelessWidget {
  const _ActionsRow({
    required this.space,
    required this.social,
    required this.liking,
    required this.socialFailed,
    required this.onLike,
    required this.onShare,
  });

  final GreenSpace space;
  final PlaceSocial social;
  final bool liking;
  final bool socialFailed;
  final VoidCallback onLike;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final quiet = space.quietScoreAvg;
    return Row(
      children: [
        Icon(
          Icons.star_rounded,
          size: 18,
          color: space.ratingAvg == null
              ? eco.cardBorder
              : AppColors.amberRating,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            [
              reviewSummaryLabel(space.ratingAvg, space.reviewCount),
              if (quiet != null) quietLabelFor(quiet),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: eco.textPrimary,
            ),
          ),
        ),
        Tooltip(
          message: socialFailed
              ? 'Showing saved likes'
              : social.likedByMe
              ? 'Unlike place'
              : 'Like place',
          child: TextButton.icon(
            onPressed: liking ? null : onLike,
            icon: Icon(
              social.likedByMe ? Icons.favorite : Icons.favorite_border,
              color: Colors.red,
              size: 22,
            ),
            label: Text('${social.likeCount}'),
            style: TextButton.styleFrom(
              foregroundColor: eco.textPrimary,
              minimumSize: const Size(48, 44),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Share place',
          onPressed: onShare,
          icon: Icon(Icons.share_outlined, color: eco.greenInk, size: 21),
        ),
      ],
    );
  }
}

class _CheckInButton extends StatelessWidget {
  const _CheckInButton({required this.checking, required this.onPressed});

  final bool checking;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: FilledButton.icon(
        onPressed: checking ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.mintGreen,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: checking
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.spa_outlined),
        label: Text(
          checking ? 'Checking your location...' : 'Check in to review',
        ),
      ),
    );
  }
}

class _LocationHero extends StatelessWidget {
  const _LocationHero({
    required this.space,
    required this.image,
    required this.showPhotoHint,
  });

  final GreenSpace space;
  final Widget image;
  final bool showPhotoHint;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 220,
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC143D2B)],
                  stops: [0.38, 1],
                ),
              ),
            ),
            if (showPhotoHint)
              const Positioned(
                top: 12,
                right: 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x66000000),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(7),
                    child: Icon(
                      Icons.zoom_in_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.eco.mintLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        space.categoryLabel.toUpperCase(),
                        style: const TextStyle(
                          color: AppColors.primaryGreen,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    space.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (space.address?.trim().isNotEmpty ?? false) ...[
                    const SizedBox(height: 4),
                    Text(
                      space.address!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.category,
    required this.address,
    required this.description,
    required this.latitude,
    required this.longitude,
  });

  final String category;
  final String? address;
  final String? description;
  final double latitude;
  final double longitude;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle('Location Information'),
          const SizedBox(height: 12),
          _InfoLine(
            icon: Icons.category_outlined,
            label: 'Category',
            value: category,
          ),
          if (address != null)
            _InfoLine(
              icon: Icons.location_on_outlined,
              label: 'Address',
              value: address!,
            ),
          if (description?.trim().isNotEmpty ?? false)
            _InfoLine(
              icon: Icons.notes_outlined,
              label: 'About',
              value: description!.trim(),
            ),
          _InfoLine(
            icon: Icons.my_location_outlined,
            label: 'Coordinates',
            value:
                '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}',
          ),
        ],
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.eco.cardBorder),
        boxShadow: [
          BoxShadow(
            color: AppColors.forestDark.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        color: context.eco.greenInk,
        fontSize: 16,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.primaryGreen),
          const SizedBox(width: 9),
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: TextStyle(
                color: context.eco.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
