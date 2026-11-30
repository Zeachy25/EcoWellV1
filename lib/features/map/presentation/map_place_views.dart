part of 'map_screen.dart';

// Widgets of the Map tab: search header with filter chips, map buttons,
// the carousel card, the list view and its cards, and empty states.

// ---------------------------------------------------------------------------
// Header: search + view toggle + category chips
// ---------------------------------------------------------------------------

/// Fill of the selected chip and the Map/List pill: forest green in light
/// mode, the brighter action green in dark mode (forest would vanish there).
Color _pillColor(BuildContext context) =>
    context.isDarkMode ? AppColors.primaryGreen : AppColors.forestDark;

class _SearchHeader extends StatelessWidget {
  const _SearchHeader({
    required this.query,
    required this.categories,
    required this.selectedCategory,
    required this.onCategory,
    required this.showList,
    required this.onToggleView,
    required this.onLight,
    this.locationBanner,
  });

  final ValueNotifier<String> query;
  final List<String> categories;
  final String? selectedCategory;
  final ValueChanged<String?> onCategory;
  final bool showList;
  final VoidCallback onToggleView;

  /// True over the map (floating, no background); false on the list page.
  final bool onLight;
  final Widget? locationBanner;

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: PlaceSearchField(
                    query: query,
                    hintText: 'Search green spaces',
                  ),
                ),
                if (!showList) ...[
                  const SizedBox(width: 10),
                  _ViewTogglePill(showList: false, onTap: onToggleView),
                ],
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                children: [
                  _FilterChip(
                    label: 'All',
                    icon: null,
                    selected: selectedCategory == null,
                    floating: onLight,
                    onTap: () => onCategory(null),
                  ),
                  for (final c in categories)
                    _FilterChip(
                      label: categoryPluralLabel(c),
                      icon: categoryIcon(c),
                      selected: selectedCategory == c,
                      floating: onLight,
                      // Tapping the active chip again shows everything.
                      onTap: () =>
                          onCategory(selectedCategory == c ? null : c),
                    ),
                ],
              ),
            ),
            if (locationBanner != null) ...[
              const SizedBox(height: 10),
              locationBanner!,
            ],
          ],
        ),
      ),
    );

    if (onLight) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.eco.surface,
        border: Border(bottom: BorderSide(color: context.eco.cardBorder)),
      ),
      child: content,
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.floating,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;

  /// Floating over the map: a shadow instead of a border.
  final bool floating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : context.eco.textPrimary;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? _pillColor(context) : context.eco.surface,
          elevation: floating && !selected ? 2 : 0,
          shadowColor: Colors.black26,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected || floating
                  ? Colors.transparent
                  : context.eco.cardBorder,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 16,
                      color: selected ? Colors.white : AppColors.primaryGreen,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dark pill that switches between the map and the list.
class _ViewTogglePill extends StatelessWidget {
  const _ViewTogglePill({required this.showList, required this.onTap});

  /// True on the list page (the pill then offers "Map").
  final bool showList;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _pillColor(context),
      shape: const StadiumBorder(),
      elevation: 4,
      shadowColor: Colors.black38,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  showList ? Icons.map_outlined : Icons.format_list_bulleted,
                  size: 18,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  showList ? 'Map' : 'List',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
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

class _LocationBanner extends StatelessWidget {
  const _LocationBanner({
    required this.message,
    required this.actionLabel,
    required this.busy,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final bool busy;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.eco.surface,
      elevation: 2,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          children: [
            Icon(
              Icons.location_off_outlined,
              size: 18,
              color: context.eco.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.eco.textSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: busy ? null : onAction,
              child: busy
                  ? const AppProgressIndicator.inline()
                  : Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Map buttons
// ---------------------------------------------------------------------------

class _MapButtons extends StatelessWidget {
  const _MapButtons({
    required this.mapType,
    required this.onMapType,
    required this.onMyLocation,
  });

  final MapType mapType;
  final ValueChanged<MapType> onMapType;
  final VoidCallback? onMyLocation;

  static const _types = [
    (MapType.normal, 'Standard', Icons.map_outlined),
    (MapType.hybrid, 'Satellite', Icons.satellite_alt_outlined),
    (MapType.terrain, 'Terrain', Icons.terrain_outlined),
  ];

  Widget _circle(BuildContext context, {required Widget child}) => Material(
    color: context.eco.surface,
    shape: const CircleBorder(),
    elevation: 3,
    shadowColor: Colors.black38,
    child: SizedBox(width: 44, height: 44, child: Center(child: child)),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _circle(
          context,
          child: PopupMenuButton<MapType>(
            tooltip: 'Map style',
            padding: EdgeInsets.zero,
            initialValue: mapType,
            onSelected: onMapType,
            icon: Icon(Icons.layers_outlined, color: context.eco.greenInk),
            itemBuilder: (_) => [
              for (final (type, label, icon) in _types)
                PopupMenuItem(
                  value: type,
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: AppColors.primaryGreen),
                      const SizedBox(width: 10),
                      Text(label),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (onMyLocation != null) ...[
          const SizedBox(height: 10),
          _circle(
            context,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: 'Center on me',
              onPressed: onMyLocation,
              icon: const Icon(Icons.my_location, color: Color(0xFF2F80ED)),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/// Photo of a place, or a calm category tile when it has none (or the
/// photo cannot load, e.g. offline and not cached).
class _PlacePhoto extends StatelessWidget {
  const _PlacePhoto({required this.space, required this.height});

  final GreenSpace space;
  final double height;

  ({Color bg, Color fg}) get _tint => switch (space.category) {
    'mangrove' || 'beach' => (
      bg: const Color(0xFFCFE3EC),
      fg: const Color(0xFF2E6F8A),
    ),
    'trail' => (bg: const Color(0xFFF3E9D6), fg: const Color(0xFF8A6A2E)),
    _ => (bg: const Color(0xFFCFE7D6), fg: AppColors.primaryGreen),
  };

  Widget _fallback() => Container(
    color: _tint.bg,
    alignment: Alignment.center,
    child: Icon(categoryIcon(space.category), size: 40, color: _tint.fg),
  );

  @override
  Widget build(BuildContext context) {
    final url = placePhotoUrl(space);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: url == null
          ? _fallback()
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              placeholder: (_, _) => _fallback(),
              errorWidget: (_, _, _) => _fallback(),
            ),
    );
  }
}

/// White label on the photo, e.g. "Garden".
class _PhotoBadge extends StatelessWidget {
  const _PhotoBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.forestDark,
        ),
      ),
    );
  }
}

/// Overall stars and review count, quiet level, distance and walking time.
class _PlaceMeta extends StatelessWidget {
  const _PlaceMeta({required this.space, required this.distance});

  final GreenSpace space;
  final double? distance;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12.5, color: context.eco.textSecondary);
    final quiet = space.quietScoreAvg;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (space.reviewCount > 0) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (space.ratingAvg != null) ...[
                const Icon(
                  Icons.star_rounded,
                  size: 16,
                  color: AppColors.amberRating,
                ),
                const SizedBox(width: 3),
              ],
              Text(
                reviewSummaryLabel(space.ratingAvg, space.reviewCount),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.eco.textPrimary,
                ),
              ),
            ],
          ),
          if (quiet != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.volume_mute_outlined,
                  size: 15,
                  color: context.eco.accent,
                ),
                const SizedBox(width: 3),
                Text(
                  quietLabelFor(quiet),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.eco.accent,
                  ),
                ),
              ],
            ),
        ] else
          Text(
            'No reviews yet',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: context.eco.textSecondary,
            ),
          ),
        if (distance != null) ...[
          Text(formatDistance(distance!), style: muted),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_walk,
                size: 14,
                color: context.eco.textSecondary,
              ),
              Text('${walkMinutes(distance!)} min', style: muted),
            ],
          ),
        ],
      ],
    );
  }
}

/// One card of the bottom carousel on the map.
class _CarouselCard extends StatelessWidget {
  const _CarouselCard({
    required this.space,
    required this.distance,
    required this.selected,
    required this.onTap,
  });

  final GreenSpace space;
  final double? distance;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: selected ? 1 : 0.96,
      duration: const Duration(milliseconds: 200),
      child: Material(
        color: context.eco.surface,
        elevation: selected ? 8 : 4,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  _PlacePhoto(space: space, height: 116),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: _PhotoBadge(space.categoryLabel),
                  ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        space.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: context.eco.textPrimary,
                        ),
                      ),
                      if (space.address != null)
                        Text(
                          space.address!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.eco.textSecondary,
                          ),
                        ),
                      const Spacer(),
                      _PlaceMeta(space: space, distance: distance),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// List view
// ---------------------------------------------------------------------------

class _ListBody extends StatelessWidget {
  const _ListBody({
    super.key,
    required this.header,
    required this.results,
    required this.distanceOf,
    required this.onOpen,
    required this.onRefresh,
    required this.onClearFilters,
    required this.onShowMap,
    required this.query,
  });

  final Widget header;
  final String query;
  final List<GreenSpace> results;
  final double? Function(GreenSpace) distanceOf;
  final ValueChanged<GreenSpace> onOpen;
  final Future<void> Function() onRefresh;
  final VoidCallback onClearFilters;
  final VoidCallback onShowMap;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.eco.surface,
      child: Column(
        children: [
          header,
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  color: AppColors.primaryGreen,
                  onRefresh: onRefresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${results.length} green '
                                  '${results.length == 1 ? 'space' : 'spaces'}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: context.eco.textPrimary,
                              ),
                            ),
                            const TextSpan(text: ' · nearest first'),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 14,
                          color: context.eco.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (results.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 32),
                          child: Center(
                            child: _NoResultsCard(
                              query: query,
                              onClear: onClearFilters,
                            ),
                          ),
                        ),
                      for (final s in results)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: _ListCard(
                            space: s,
                            distance: distanceOf(s),
                            onTap: () => onOpen(s),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 20,
                  child: Center(
                    child: _ViewTogglePill(showList: true, onTap: onShowMap),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ListCard extends StatelessWidget {
  const _ListCard({
    required this.space,
    required this.distance,
    required this.onTap,
  });

  final GreenSpace space;
  final double? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              children: [
                _PlacePhoto(space: space, height: 168),
                Positioned(
                  left: 12,
                  top: 12,
                  child: _PhotoBadge(space.categoryLabel),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            space.name,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: context.eco.textPrimary,
            ),
          ),
          if (space.address != null) ...[
            const SizedBox(height: 2),
            Text(
              space.address!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: context.eco.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 6),
          _PlaceMeta(space: space, distance: distance),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty and error states
// ---------------------------------------------------------------------------

class _NoResultsCard extends StatelessWidget {
  const _NoResultsCard({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    return Material(
      color: context.eco.surface,
      elevation: 4,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 36,
              color: context.eco.textTertiary,
            ),
            const SizedBox(height: 8),
            Text(
              q.isEmpty ? 'No places match this filter' : 'No places match “$q”',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.eco.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Try a place name, category, or address.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.eco.textSecondary, fontSize: 13),
            ),
            TextButton(onPressed: onClear, child: const Text('Clear filters')),
          ],
        ),
      ),
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 64, color: AppColors.primaryGreen),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              if (actionLabel != null) ...[
                const SizedBox(height: 16),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
