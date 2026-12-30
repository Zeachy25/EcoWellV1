import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../community/domain/place_rating.dart';
import '../../community/presentation/user_place_map_sheet.dart';
import '../../reviews/domain/place_review.dart' show quietLabelFor;
import '../data/community_places_repository.dart';
import '../domain/community_place.dart';
import 'community_places_section.dart' show CommunityPlacePhoto;

/// A place discovered by the community: a user's photo, how many people
/// found it calming, directions and "Report this place". It has no visits
/// or stress checks, since it is not a registered green space.
class CommunityPlaceScreen extends ConsumerStatefulWidget {
  const CommunityPlaceScreen({super.key, required this.place});

  final CommunityPlace place;

  @override
  ConsumerState<CommunityPlaceScreen> createState() =>
      _CommunityPlaceScreenState();
}

class _CommunityPlaceScreenState extends ConsumerState<CommunityPlaceScreen> {
  bool _reporting = false;

  Future<void> _report() async {
    final reason = await showEcoSheet<PlaceReportReason>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _ReportSheet(),
    );
    if (reason == null || !mounted) return;
    setState(() => _reporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(communityPlacesRepositoryProvider)
          .report(widget.place.id, reason);
      ref.invalidate(communityPlacesProvider);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Thanks. This place is now hidden for you.'),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      logDebug('Report place error: $e');
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'report this place')),
        ),
      );
      if (mounted) setState(() => _reporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final p = widget.place;
    final postId = p.photoPostId;
    return Scaffold(
      backgroundColor: eco.background,
      appBar: AppBar(title: const Text('Community spot')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            // The photo opens the post it came from.
            InkWell(
              onTap: postId == null
                  ? null
                  : () => context.push<void>('/post/$postId'),
              child: Stack(
                children: [
                  CommunityPlacePhoto(path: p.photoPath, height: 240),
                  if (p.photoBy case final name?)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _PhotoCredit(name: name),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    p.name,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                  if (p.address case final address?) ...[
                    const SizedBox(height: 2),
                    Text(address, style: TextStyle(color: eco.textSecondary)),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    '${p.peopleText} here',
                    style: TextStyle(color: eco.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: eco.infoLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Community spot, not a registered green space. Visits '
                      'and stress checks are not available here.',
                      style: TextStyle(fontSize: 13, color: eco.infoText),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _RatingBox(place: p),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () =>
                        openUserPlaceDirections(context, p.lat, p.lng),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.directions_walk),
                    label: const Text('Get directions'),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _reporting ? null : _report,
                    style: TextButton.styleFrom(
                      foregroundColor: eco.textSecondary,
                    ),
                    child: const Text('Report this place'),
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

class _PhotoCredit extends StatelessWidget {
  const _PhotoCredit({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xD90F2A1E),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'Photo by $name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// "4 of 5 say it is calming", then how many gave each answer.
class _RatingBox extends StatelessWidget {
  const _RatingBox({required this.place});

  final CommunityPlace place;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final quiet = place.quietAvg;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: eco.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Community rating',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: eco.textSecondary,
            ),
          ),
          Text(
            '${place.calmingShare} say it is calming',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: eco.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          for (final a in CalmAnswer.values)
            _AnswerBar(
              label: a.label,
              count: place.countOf(a),
              total: place.userCount,
            ),
          if (quiet != null) ...[
            Divider(height: 20, color: eco.cardBorder),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Quiet level',
                    style: TextStyle(fontSize: 13.5, color: eco.textPrimary),
                  ),
                ),
                Text(
                  '${quiet.toStringAsFixed(1)} · ${quietLabelFor(quiet)}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: eco.accent,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AnswerBar extends StatelessWidget {
  const _AnswerBar({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final style = TextStyle(fontSize: 13.5, color: eco.textPrimary);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text(label, style: style)),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : count / total,
                  minHeight: 8,
                  backgroundColor: eco.cardBorder,
                  color: eco.accent,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 30,
            child: Text(
              '$count',
              textAlign: TextAlign.end,
              style: style.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportSheet extends StatelessWidget {
  const _ReportSheet();

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Why are you reporting this place?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: eco.textPrimary,
              ),
            ),
          ),
          for (final r in PlaceReportReason.values)
            ListTile(
              title: Text(r.label),
              onTap: () => Navigator.of(context).pop(r),
            ),
        ],
      ),
    );
  }
}
