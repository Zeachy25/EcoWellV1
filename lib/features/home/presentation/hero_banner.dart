import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../weather/data/weather_providers.dart';

/// Home banner: "TODAY IN MATI · Where will you unwind today?" over a row
/// of real nearby places to swipe through (photo, Quiet Score, distance).
/// Closest first when the location is known, otherwise the quietest.
class HeroBanner extends ConsumerWidget {
  const HeroBanner({super.key});

  /// How many places the row shows.
  static const _count = 6;

  /// Banner height, used by home_screen.dart for the green behind it.
  static double heightFor(BuildContext context) =>
      Responsive.size(context, 74) + _cardH(context) + 8;

  static double _cardW(BuildContext context) => Responsive.size(context, 168);
  static double _cardH(BuildContext context) => Responsive.size(context, 214);

  /// Shown for places without a photo, so a card never looks empty.
  static const _fallbacks = [
    'assets/images/bg.png',
    'assets/images/f2.png',
    'assets/images/f3.png',
    'assets/images/f4.png',
    'assets/images/f5.png',
    'assets/images/f6.png',
    'assets/images/f7.png',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaces = ref.watch(greenSpacesProvider);
    final position = ref.watch(userPositionProvider).value;
    final label = ref.watch(weatherProvider).value?.placeLabel ?? '';
    final town = label.split(',').first.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          town.isEmpty ? 'TODAY NEAR YOU' : 'TODAY IN ${town.toUpperCase()}',
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 12),
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            color: const Color(0xFF8DE2C8),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Where will you unwind today?',
          maxLines: 2,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 24),
            fontWeight: FontWeight.w800,
            height: 1.15,
            color: Colors.white,
          ),
        ),
        SizedBox(height: Responsive.size(context, 12)),
        SizedBox(
          height: _cardH(context),
          child: spaces.when(
            loading: () => _row(context, [for (var i = 0; i < 3; i++) null]),
            error: (_, _) => _row(context, const [null]),
            data: (list) {
              final picks = _pick(list, position);
              if (picks.isEmpty) return _row(context, const [null]);
              return _row(context, [
                for (final p in picks) (p, _distance(p, position)),
              ]);
            },
          ),
        ),
      ],
    );
  }

  /// Closest first when the location is known, otherwise the quietest
  /// (rated places first).
  static List<GreenSpace> _pick(List<GreenSpace> list, Position? position) {
    final sorted = [...list];
    if (position != null) {
      sorted.sort(
        (a, b) => _distance(a, position)!.compareTo(_distance(b, position)!),
      );
    } else {
      sorted.sort(
        (a, b) => (b.quietScoreAvg ?? 0).compareTo(a.quietScoreAvg ?? 0),
      );
    }
    return sorted.take(_count).toList();
  }

  static double? _distance(GreenSpace s, Position? p) => p == null
      ? null
      : Geolocator.distanceBetween(p.latitude, p.longitude, s.lat, s.lng);

  /// A row of cards; null entries are loading placeholders.
  Widget _row(BuildContext context, List<(GreenSpace, double?)?> items) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      physics: const BouncingScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) {
        final item = items[i];
        return item == null
            ? _PlaceholderCard(width: _cardW(context))
            : _PlaceCard(
                space: item.$1,
                distance: item.$2,
                width: _cardW(context),
                fallback: _fallbacks[i % _fallbacks.length],
              );
      },
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({
    required this.space,
    required this.distance,
    required this.width,
    required this.fallback,
  });

  final GreenSpace space;
  final double? distance;
  final double width;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final photo = space.photoUrl;
    final quiet = space.quietRatingCount > 0 && space.quietScoreAvg != null
        ? 'Quiet ${space.quietScoreAvg!.toStringAsFixed(1)}'
        : 'New place';
    final meta = [
      if (distance != null) formatDistance(distance!),
      if (space.category != null && space.category!.trim().isNotEmpty)
        _title(space.category!),
    ].join(' · ');
    final fallbackImage = Image.asset(
      fallback,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF2F8A62)),
    );

    return Semantics(
      button: true,
      label: '${space.name}. $quiet. $meta',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => context.push<void>('/location/${space.id}', extra: space),
        child: Container(
          width: width,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF143D2B).withValues(alpha: 0.25),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null && photo.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: photo,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => fallbackImage,
                  errorWidget: (_, _, _) => fallbackImage,
                )
              else
                fallbackImage,
              // Darker at the bottom so the white text stays readable.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.45, 1],
                    colors: [Colors.transparent, Color(0xD9081E14)],
                  ),
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    quiet,
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 11.5),
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF1F6B45),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 10,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      space.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 15),
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: Colors.white,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 12),
                          color: Colors.white.withValues(alpha: 0.85),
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

  static String _title(String s) {
    final t = s.trim();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }
}

/// A soft card while places load (or when none could load).
class _PlaceholderCard extends StatelessWidget {
  const _PlaceholderCard({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.park_outlined,
        color: Colors.white.withValues(alpha: 0.5),
        size: 34,
      ),
    );
  }
}
