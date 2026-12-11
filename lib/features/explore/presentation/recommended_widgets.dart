import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/glass.dart';
import '../../map/domain/green_space.dart';
import '../../map/presentation/map_helpers.dart';
import '../../map/presentation/place_photo_marker.dart';
import '../domain/recommended_place.dart';

const _gold = Color(0xFFB7791F);

/// Opens a place's page.
void openPlace(BuildContext context, GreenSpace space) =>
    context.push<void>('/location/${space.id}', extra: space);

/// Why a place is recommended, in one line: "↓3.4 · ★4.7 · Quiet 4.8".
/// Only the parts that are known.
class RecommendedReason extends StatelessWidget {
  const RecommendedReason({
    super.key,
    required this.place,
    this.color,
    this.fontSize = 12,
  });

  final RecommendedPlace place;
  final Color? color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final muted = color ?? context.eco.textSecondary;
    final green = context.isDarkMode
        ? const Color(0xFF3DD68C)
        : AppColors.primaryGreen;
    final stress = place.stressText;
    final calmer = (place.avgReduction ?? 0) > 0;
    final style = TextStyle(fontSize: fontSize, color: muted);
    final parts = <InlineSpan>[
      if (stress != null)
        TextSpan(
          text: 'Stress $stress',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: calmer ? green : const Color(0xFFC2410C),
          ),
        ),
      if (place.ratingAvg != null)
        TextSpan(
          children: [
            const TextSpan(
              text: '★ ',
              style: TextStyle(color: _gold),
            ),
            TextSpan(text: place.ratingAvg!.toStringAsFixed(1)),
          ],
        ),
      if (place.quietAvg != null)
        TextSpan(text: 'Quiet ${place.quietAvg!.toStringAsFixed(1)}'),
    ];
    if (parts.isEmpty) {
      return Text('New: not enough ratings yet', style: style);
    }
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const TextSpan(text: '  ·  '),
            parts[i],
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// The value a place is ranked by, big, with what it is and what it is
/// based on: "↓2.8 avg stress drop · 15 visits".
class RankingValue extends StatelessWidget {
  const RankingValue({
    super.key,
    required this.place,
    required this.ranking,
    this.color,
  });

  final RecommendedPlace place;
  final PlaceRanking ranking;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final muted = color ?? context.eco.textSecondary;
    final green = context.isDarkMode
        ? const Color(0xFF3DD68C)
        : AppColors.primaryGreen;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: place.valueText(ranking),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: ranking == PlaceRanking.rated ? _gold : green,
            ),
          ),
          TextSpan(
            text: '  ${place.unitText(ranking)} · '
                '${place.basisText(ranking)}',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// "EcoWell pick" on a recommended place's photo.
class EcoWellPickBadge extends StatelessWidget {
  const EcoWellPickBadge({super.key, this.label = 'EcoWell pick'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.eco, size: 13, color: AppColors.primaryGreen),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryGreen,
            ),
          ),
        ],
      ),
    );
  }
}

/// The place photo, or its type icon on mint when there is none.
class PlacePhoto extends StatelessWidget {
  const PlacePhoto({super.key, required this.space, this.height, this.width});

  final GreenSpace space;
  final double? height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final url = placePhotoUrl(space);
    Widget fallback() => Container(
      height: height,
      width: width,
      color: context.eco.mintLight,
      alignment: Alignment.center,
      child: Icon(categoryIcon(space.category), color: AppColors.primaryGreen),
    );
    if (url == null) return fallback();
    return CachedNetworkImage(
      imageUrl: url,
      height: height,
      width: width,
      fit: BoxFit.cover,
      placeholder: (_, _) => fallback(),
      errorWidget: (_, _, _) => fallback(),
    );
  }
}

/// A photo card: badge, name, reason line and "1.2 km · Forest".
/// [glass] for Home (frosted), otherwise a plain card for Explore.
class RecommendedCard extends StatelessWidget {
  const RecommendedCard({
    super.key,
    required this.place,
    this.distanceMeters,
    this.glass = false,
    this.width = 200,
    this.photoHeight = 116,
    this.badge = true,
    this.ranking,
    this.rank,
  });

  final RecommendedPlace place;
  final double? distanceMeters;
  final bool glass;
  final double width;
  final double photoHeight;
  final bool badge;

  /// Ranked list this card is in: the badge says "#[rank] Most calming"
  /// and the card shows that ranking's value instead of the summary line.
  final PlaceRanking? ranking;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final s = place.space;
    final eco = context.eco;
    final g = context.glass;
    final textColor = glass ? g.text : eco.textPrimary;
    final mutedColor = glass ? g.textSecondary : eco.textSecondary;
    final meta = [
      if (distanceMeters != null) formatDistance(distanceMeters!),
      if ((s.category ?? '').isNotEmpty) s.category!,
    ].join(' · ');

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            PlacePhoto(space: s, height: photoHeight, width: width),
            if (badge)
              Positioned(
                left: 8,
                top: 8,
                child: ranking != null && rank != null
                    ? EcoWellPickBadge(label: '#$rank ${ranking!.label}')
                    : const EcoWellPickBadge(),
              ),
          ],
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
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 4),
              if (ranking != null)
                RankingValue(
                  place: place,
                  ranking: ranking!,
                  color: mutedColor,
                )
              else
                RecommendedReason(place: place, color: mutedColor),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: mutedColor),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return SizedBox(
      width: width,
      child: glass
          ? GlassPanel(
              blur: true,
              radius: 22,
              padding: EdgeInsets.zero,
              onTap: () => openPlace(context, s),
              semanticLabel: 'Recommended: ${s.name}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: content,
              ),
            )
          : Material(
              color: eco.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: eco.cardBorder),
              ),
              child: InkWell(onTap: () => openPlace(context, s), child: content),
            ),
    );
  }
}
