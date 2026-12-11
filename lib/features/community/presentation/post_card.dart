import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/full_screen_image_viewer.dart';
import '../../map/domain/green_space.dart';
import '../../runs/presentation/run_route_preview.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'post_image_collage.dart';
import 'share_preview.dart';
import 'user_avatar.dart';
import 'user_place_map_sheet.dart';

enum PostMenuAction { delete, report }

/// "Today at 4:05 PM", "Yesterday at 9:00 AM", "Oct 19 at 4:05 PM", or
/// "Oct 19, 2025 at 4:05 PM" for another year.
String postTimeLabel(DateTime d, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final todayDay = DateTime(today.year, today.month, today.day);
  final diff = todayDay.difference(day).inDays;
  final time = formatTime(d);
  if (diff == 0) return 'Today at $time';
  if (diff == 1) return 'Yesterday at $time';
  final date = d.year == today.year
      ? formatShortDate(d)
      : '${formatShortDate(d)}, ${d.year}';
  return '$date at $time';
}

/// The likes line under a post: "You and 23 others liked this",
/// "Ana R. liked this", or "Be the first to like this".
String postLikesLabel(FeedPost p) {
  if (p.likeCount <= 0) return 'Be the first to like this';
  final String who;
  if (p.likedByMe) {
    who = 'You';
  } else if (p.likers.isNotEmpty) {
    who = p.likers.first.name;
  } else {
    return '${formatCount(p.likeCount)} '
        '${p.likeCount == 1 ? 'like' : 'likes'}';
  }
  final others = p.likeCount - 1;
  if (others <= 0) return '$who liked this';
  return '$who and ${formatCount(others)} '
      '${others == 1 ? 'other' : 'others'} liked this';
}

/// One post (Explore, a profile, one post), top to bottom:
/// author / place and time, caption, a stats row (visit, stress, quiet
/// score), photos, who liked it + comment count, then Like | Comment | Share.
class PostCard extends StatelessWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.isMine,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    required this.onMenu,
    this.onAuthorTap,
    this.onPlaceTap,
    this.onLikesTap,
    this.edgeToEdge = false,
    this.fullCaption = false,
  });

  final FeedPost post;
  final bool isMine;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final ValueChanged<PostMenuAction> onMenu;

  /// Opens the author's profile when set (tap on avatar or name).
  final ValueChanged<String>? onAuthorTap;

  /// Opens a shared place when set.
  final ValueChanged<GreenSpace>? onPlaceTap;

  /// Opens the "Liked by" list (tap on the likes line) when set.
  final VoidCallback? onLikesTap;

  /// Full-width section without rounded corners (the Explore feed);
  /// otherwise a rounded card (profile, single post).
  final bool edgeToEdge;

  /// Show the whole caption (the post's own page). In feeds it shows one
  /// line with "See more", like Facebook.
  final bool fullCaption;

  void _openPhotos(
    BuildContext context,
    String postId,
    List<String> photoUrls,
    int index,
  ) {
    Navigator.of(context, rootNavigator: true).push(
      FullScreenImageViewer.route(
        imageUrls: photoUrls,
        initialIndex: index,
        heroTagPrefix: postId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = post;
    final eco = context.eco;
    final radius = edgeToEdge ? 0.0 : Responsive.radius(context, 18);
    final pad = Responsive.size(context, 16);
    final hasCaption = p.caption != null && p.caption!.trim().isNotEmpty;
    final photoUrls = [
      for (final path in p.photoPaths) CommunityRepository.photoUrl(path),
    ];
    final stats = _PostStats.of(context, p);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Author, place and time, menu ──
        Padding(
          padding: EdgeInsets.fromLTRB(pad, pad, pad - 8, 0),
          child: Row(
            // Top-aligned so the menu sits on the name's line, not in the
            // middle of the two lines.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: onAuthorTap == null
                    ? null
                    : () => onAuthorTap!(p.author.id),
                child: UserAvatar(
                  name: p.author.name,
                  url: p.author.avatarUrl,
                  radius: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: onAuthorTap == null
                          ? null
                          : () => onAuthorTap!(p.author.id),
                      child: Text(
                        p.author.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: Responsive.fontSize(context, 15),
                          color: eco.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    // A place people added (with a pin) opens its small map.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: p.userPlace == null
                          ? null
                          : () => showUserPlaceMap(context, p.userPlace!),
                      child: Row(
                      children: [
                        Icon(
                          p.run == null
                              ? Icons.location_on_outlined
                              : (p.run!.isRun
                                    ? Icons.directions_run
                                    : Icons.directions_walk),
                          size: 14,
                          color: eco.textSecondary,
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            [
                              if (p.run != null) p.run!.title,
                              if (p.showsPlaceName) p.placeName,
                              postTimeLabel(p.createdAt),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 12.5),
                              color: p.userPlace == null
                                  ? eco.textSecondary
                                  : AppColors.mintGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                    ),
                  ],
                ),
              ),
              // Lifted so the dots sit on the name's line.
              Transform.translate(
                offset: const Offset(0, -10),
                child: PopupMenuButton<PostMenuAction>(
                tooltip: 'More',
                onSelected: onMenu,
                itemBuilder: (_) => [
                  if (isMine)
                    const PopupMenuItem(
                      value: PostMenuAction.delete,
                      child: Text('Delete post'),
                    )
                  else
                    const PopupMenuItem(
                      value: PostMenuAction.report,
                      child: Text('Report post'),
                    ),
                ],
                icon: Icon(Icons.more_horiz, color: eco.textSecondary),
              ),
              ),
            ],
          ),
        ),

        // ── Caption ──
        if (hasCaption)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
            child: _Caption(
              text: p.caption!.trim(),
              expanded: fullCaption,
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 15),
                height: 1.4,
                color: eco.textPrimary,
              ),
            ),
          ),

        // ── Visit, stress, quiet score ──
        if (stats.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 14, pad, 2),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0)
                      VerticalDivider(
                        width: 28,
                        thickness: 1,
                        color: eco.cardBorder,
                      ),
                    stats[i],
                  ],
                ],
              ),
            ),
          ),

        if (p.isShare)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
            child: p.sharedPost != null
                ? PostSharePreview(
                    post: p.sharedPost!,
                    heroPrefix: '${p.id}_shared',
                  )
                : p.sharedPlace != null
                ? PlaceSharePreview(
                    place: p.sharedPlace!,
                    onTap: onPlaceTap == null
                        ? null
                        : () => onPlaceTap!(p.sharedPlace!),
                  )
                : UnavailableShareCard(
                    message: p.sharedPlaceId != null
                        ? 'Place unavailable'
                        : 'Original post unavailable',
                  ),
          ),

        // ── Run route (edge to edge) ──
        if (p.run != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: Responsive.size(context, 220),
            child: Semantics(
              label: 'Map of the ${p.run!.isRun ? 'run' : 'walk'} route',
              child: RunRoutePreview(route: p.run!.route),
            ),
          ),
        ],

        // ── Photos (edge to edge) ──
        if (photoUrls.isNotEmpty) ...[
          const SizedBox(height: 12),
          PostImageCollage(
            imageUrls: photoUrls,
            postId: p.id,
            onImageTap: (index) =>
                _openPhotos(context, p.id, photoUrls, index),
          ),
        ],

        // ── Who liked it (left), comments (right) ──
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 12, pad, 12),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: p.likeCount > 0 ? onLikesTap : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        if (p.likers.isNotEmpty) ...[
                          _LikerStack(likers: p.likers),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            postLikesLabel(p),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 13),
                              color: eco.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              InkWell(
                onTap: onComments,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Text(
                    '${formatCount(p.commentCount)} '
                    '${p.commentCount == 1 ? 'comment' : 'comments'}',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 13),
                      color: eco.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── Like | Comment | Share ──
        Container(
          decoration: BoxDecoration(
            color: eco.background,
            border: Border(top: BorderSide(color: eco.cardBorder)),
          ),
          child: IntrinsicHeight(
            child: Row(
              children: [
                _BarButton(
                  label: p.likedByMe ? 'Liked' : 'Like',
                  icon: p.likedByMe ? Icons.favorite : Icons.favorite_border,
                  color: p.likedByMe ? AppColors.primaryGreen : eco.greenInk,
                  semanticsLabel: p.likedByMe ? 'Unlike' : 'Like',
                  onTap: onLike,
                ),
                VerticalDivider(width: 1, thickness: 1, color: eco.cardBorder),
                _BarButton(
                  label: 'Comment',
                  icon: Icons.chat_bubble_outline,
                  color: eco.greenInk,
                  onTap: onComments,
                ),
                VerticalDivider(width: 1, thickness: 1, color: eco.cardBorder),
                _BarButton(
                  label: 'Share',
                  icon: Icons.ios_share,
                  color: p.isShareUnavailable
                      ? eco.textTertiary
                      : eco.greenInk,
                  semanticsLabel: p.isShareUnavailable
                      ? 'Original unavailable'
                      : 'Share',
                  onTap: p.isShareUnavailable ? null : onShare,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (edgeToEdge) {
      return Container(
        margin: EdgeInsets.only(bottom: Responsive.size(context, 8)),
        color: eco.surface,
        child: content,
      );
    }
    return Container(
      margin: EdgeInsets.only(bottom: Responsive.size(context, 16)),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: eco.cardBorder),
        boxShadow: eco.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }
}

/// The stats row: only the numbers this post has.
abstract final class _PostStats {
  static List<Widget> of(BuildContext context, FeedPost p) {
    final eco = context.eco;
    final out = <Widget>[];
    final run = p.run;
    if (run != null) {
      final pace = run.paceSecondsPerKm;
      return [
        _Stat(label: 'Distance', value: '${formatKm(run.distanceMeters)} km'),
        _Stat(label: 'Time', value: formatTimer(run.durationSeconds)),
        if (pace != null)
          _Stat(label: 'Pace', value: '${formatPace(pace)} /km'),
      ];
    }
    if (p.visitMinutes != null) {
      out.add(
        _Stat(label: 'Visit', value: formatDuration(p.visitMinutes! * 60.0)),
      );
    }
    final r = p.stressReduction;
    if (r != null) {
      out.add(
        _Stat(
          label: 'Stress',
          value: r > 0
              ? '↓$r'
              : r < 0
              ? '↑${-r}'
              : 'No change',
          color: r > 0
              ? AppColors.primaryGreen
              : r < 0
              ? AppColors.streakOrange
              : eco.textPrimary,
        ),
      );
    }
    // The poster's own quiet rating from this visit, not the place's
    // average: a post without a visit shows none.
    if (p.quietLevel != null) {
      out.add(_Stat(label: 'Quiet', value: '${p.quietLevel}/5'));
    }
    return out;
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 12),
              color: context.eco.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 20),
                fontWeight: FontWeight.w600,
                color: color ?? context.eco.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Up to three overlapping liker avatars.
class _LikerStack extends StatelessWidget {
  const _LikerStack({required this.likers});

  final List<Liker> likers;

  @override
  Widget build(BuildContext context) {
    final shown = likers.take(3).toList();
    return SizedBox(
      width: 16.0 * shown.length + 8,
      height: 24,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: 16.0 * i,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: context.eco.surface,
                child: UserAvatar(
                  name: shown[i].name,
                  url: shown[i].avatarUrl,
                  radius: 10,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.semanticsLabel,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: semanticsLabel ?? label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 13),
                    fontWeight: FontWeight.w700,
                    color: color,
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


/// A post caption: one line ending in "… See more" when it is longer;
/// tapping it shows the whole caption.
class _Caption extends StatefulWidget {
  const _Caption({
    required this.text,
    required this.style,
    this.expanded = false,
  });

  final String text;
  final TextStyle style;
  final bool expanded;

  @override
  State<_Caption> createState() => _CaptionState();
}

class _CaptionState extends State<_Caption> {
  late bool _expanded = widget.expanded;

  @override
  void didUpdateWidget(_Caption old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _expanded = widget.expanded;
  }

  @override
  Widget build(BuildContext context) {
    if (_expanded) return Text(widget.text, style: widget.style);
    final more = TextStyle(
      fontWeight: FontWeight.w700,
      color: context.eco.textSecondary,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        final full = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: direction,
          textScaler: scaler,
        )..layout(maxWidth: width);
        if (!full.didExceedMaxLines) {
          full.dispose();
          return Text(widget.text, style: widget.style);
        }
        // Room for "… See more" at the end of the one line.
        const tail = '… ';
        final tailPainter = TextPainter(
          text: TextSpan(
            style: widget.style,
            children: [
              const TextSpan(text: tail),
              TextSpan(text: 'See more', style: more),
            ],
          ),
          textDirection: direction,
          textScaler: scaler,
        )..layout();
        final cut = full
            .getPositionForOffset(
              Offset(
                (width - tailPainter.width).clamp(0, width).toDouble(),
                full.height / 2,
              ),
            )
            .offset;
        var shown = widget.text.substring(0, cut.clamp(0, widget.text.length));
        // Do not end on half a word when a space is close by.
        final space = shown.lastIndexOf(' ');
        if (space > shown.length - 12 && space > 0) {
          shown = shown.substring(0, space);
        }
        full.dispose();
        tailPainter.dispose();
        return Semantics(
          button: true,
          label: '${widget.text}. See more',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = true),
            child: Text.rich(
              TextSpan(
                style: widget.style,
                children: [
                  TextSpan(text: '${shown.trimRight()}$tail'),
                  TextSpan(text: 'See more', style: more),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.clip,
            ),
          ),
        );
      },
    );
  }
}
