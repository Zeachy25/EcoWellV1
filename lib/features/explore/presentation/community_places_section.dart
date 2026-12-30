import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/eco_colors.dart';
import '../../community/data/community_repository.dart';
import '../data/community_places_repository.dart';
import '../domain/community_place.dart';
import 'community_place_screen.dart';

const _subtitle = 'Spots other users posted and found calming';

void _open(BuildContext context, Widget screen) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));
}

/// "Discovered by the community" on Explore, under the green spaces.
/// Hidden while there is nothing to recommend.
class CommunityPlacesSection extends ConsumerWidget {
  const CommunityPlacesSection({super.key});

  static const _shown = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(communityPlacesProvider).value ?? const [];
    if (places.isEmpty) return const SizedBox.shrink();
    final eco = context.eco;
    return Container(
      color: eco.surfaceMuted,
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Discovered by the community',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _open(context, const CommunityPlacesScreen()),
                  child: const Text('See all'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              _subtitle,
              style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, p) in places.take(_shown).indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  SizedBox(width: 210, child: _CommunityPlaceCard(place: p)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "See all": every recommended community place.
class CommunityPlacesScreen extends ConsumerWidget {
  const CommunityPlacesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final async = ref.watch(communityPlacesProvider);
    final places = async.value ?? const <CommunityPlace>[];
    return Scaffold(
      backgroundColor: eco.background,
      appBar: AppBar(title: const Text('Discovered by the community')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(communityPlacesProvider.future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Text(
              '$_subtitle. The places with the most people come first. They '
              'are not registered green spaces.',
              style: TextStyle(fontSize: 13, color: eco.textSecondary),
            ),
            const SizedBox(height: 14),
            if (places.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: async.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : Text(
                        'No community spots yet. Post a photo at a nature '
                        'spot and rate it to help others find it.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: eco.textSecondary),
                      ),
              ),
            for (final p in places)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _CommunityPlaceCard(place: p, photoHeight: 170),
              ),
          ],
        ),
      ),
    );
  }
}

class _CommunityPlaceCard extends StatelessWidget {
  const _CommunityPlaceCard({required this.place, this.photoHeight = 120});

  final CommunityPlace place;
  final double photoHeight;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final muted = TextStyle(fontSize: 12, color: eco.textSecondary);
    return Material(
      color: eco.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: eco.cardBorder),
      ),
      child: InkWell(
        onTap: () => _open(context, CommunityPlaceScreen(place: place)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CommunityPlacePhoto(path: place.photoPath, height: photoHeight),
                const Positioned(left: 8, top: 8, child: _CommunityBadge()),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: eco.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      text: place.calmingShare,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: eco.accent,
                      ),
                      children: [
                        TextSpan(text: ' say it is calming', style: muted),
                      ],
                    ),
                    style: const TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    place.peopleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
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

/// A photo a user posted at the place.
class CommunityPlacePhoto extends StatelessWidget {
  const CommunityPlacePhoto({
    super.key,
    required this.path,
    required this.height,
  });

  final String path;
  final double height;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget fallback() => Container(
      height: height,
      width: double.infinity,
      color: eco.mintLight,
      alignment: Alignment.center,
      child: Icon(Icons.landscape_outlined, size: 32, color: eco.accent),
    );
    return CachedNetworkImage(
      imageUrl: CommunityRepository.photoUrl(path),
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      placeholder: (_, _) => fallback(),
      errorWidget: (_, _, _) => fallback(),
    );
  }
}

class _CommunityBadge extends StatelessWidget {
  const _CommunityBadge();

  static const _blue = Color(0xFF1F4E79);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.group, size: 13, color: _blue),
          SizedBox(width: 4),
          Text(
            'Community',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _blue,
            ),
          ),
        ],
      ),
    );
  }
}
