import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/utils/responsive.dart';
import 'skeleton.dart';

class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = Responsive.horizontalPadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: Responsive.size(context, 16)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Skeleton(
            height: Responsive.size(context, 176),
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        SizedBox(height: Responsive.size(context, 16)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Skeleton(
            height: Responsive.size(context, 56),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        SizedBox(height: Responsive.size(context, 24)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: SkeletonLine(width: Responsive.size(context, 180), height: 18),
        ),
        SizedBox(height: Responsive.size(context, 14)),
        const PlaceCardSkeleton(),
      ],
    );
  }
}

class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = Responsive.horizontalPadding(context);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(pad, 16, pad, 96),
      children: [
        const Skeleton(
          height: 150,
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Skeleton(
                height: 106,
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Skeleton(
                height: 106,
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const SkeletonLine(width: 150, height: 18),
        const SizedBox(height: 12),
        const Skeleton(
          height: 170,
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
        const SizedBox(height: 20),
        const SkeletonLine(width: 120, height: 16),
        const SizedBox(height: 10),
        const ListTileSkeleton(),
        const ListTileSkeleton(),
        const ListTileSkeleton(),
      ],
    );
  }
}

class WeatherSkeleton extends StatelessWidget {
  const WeatherSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        const Skeleton(
          height: 196,
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        const SizedBox(height: 20),
        const SkeletonLine(width: 110, height: 18),
        const SizedBox(height: 12),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 5,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, _) => const Skeleton(
              width: 74,
              height: 104,
              borderRadius: BorderRadius.all(Radius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 24),
        const SkeletonLine(width: 96, height: 18),
        const SizedBox(height: 12),
        const Skeleton(
          height: 72,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        const SizedBox(height: 10),
        const Skeleton(
          height: 72,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        const SizedBox(height: 10),
        const Skeleton(
          height: 72,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        const SizedBox(height: 24),
        const SkeletonLine(width: 140, height: 18),
        const SizedBox(height: 12),
        const Skeleton(
          height: 78,
          borderRadius: BorderRadius.all(Radius.circular(15)),
        ),
        const Skeleton(
          height: 78,
          borderRadius: BorderRadius.all(Radius.circular(15)),
        ),
      ],
    );
  }
}

class MapLoadingView extends StatelessWidget {
  const MapLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          flex: 5,
          child: Container(
            color: AppColors.mintLight,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.park_outlined,
                    size: 56,
                    color: AppColors.mintGreen,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Finding calm places near you…',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          flex: 4,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, _) => const Skeleton(
                height: 92,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PlaceCardSkeleton extends StatelessWidget {
  final double imageHeight;

  const PlaceCardSkeleton({super.key, this.imageHeight = 176});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: Responsive.size(context, 14)),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Responsive.radius(context, 20)),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Skeleton(
            height: Responsive.size(context, imageHeight),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(Responsive.radius(context, 20)),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(Responsive.size(context, 14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(
                  height: Responsive.size(context, 14),
                  width: Responsive.size(context, 180),
                ),
                SizedBox(height: Responsive.size(context, 10)),
                SkeletonLine(
                  height: Responsive.size(context, 10),
                  width: double.infinity,
                ),
                SizedBox(height: Responsive.size(context, 6)),
                SkeletonLine(
                  height: Responsive.size(context, 10),
                  width: Responsive.size(context, 140),
                ),
                SizedBox(height: Responsive.size(context, 12)),
                Skeleton(
                  height: Responsive.size(context, 28),
                  width: Responsive.size(context, 84),
                  borderRadius: BorderRadius.circular(
                    Responsive.radius(context, 14),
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

class PostCardSkeleton extends StatelessWidget {
  const PostCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final radius = Responsive.radius(context, 18);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: AppShadows.card,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SkeletonCircle(size: 42),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(width: 130, height: 12),
                      SizedBox(height: 8),
                      SkeletonLine(width: 88, height: 10),
                    ],
                  ),
                ),
                Skeleton(
                  height: 30,
                  width: 30,
                  borderRadius: BorderRadius.circular(10),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const SkeletonLine(height: 11),
            const SizedBox(height: 7),
            const SkeletonLine(height: 11, width: 200),
            const SizedBox(height: 14),
            Skeleton(
              height: 190,
              borderRadius: BorderRadius.circular(
                Responsive.radius(context, 14),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Skeleton(
                  height: 30,
                  width: 76,
                  borderRadius: BorderRadius.circular(15),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  height: 30,
                  width: 76,
                  borderRadius: BorderRadius.circular(15),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  height: 30,
                  width: 62,
                  borderRadius: BorderRadius.circular(15),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class FeedSkeleton extends StatelessWidget {
  final int count;

  const FeedSkeleton({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [for (var i = 0; i < count; i++) const PostCardSkeleton()],
    );
  }
}

class ProfileSkeleton extends StatelessWidget {
  const ProfileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const Skeleton(height: 170),
        Transform.translate(
          offset: const Offset(0, -40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonCircle(size: 88),
                const SizedBox(height: 14),
                const SkeletonLine(width: 150, height: 18),
                const SizedBox(height: 10),
                const SkeletonLine(width: 220, height: 11),
                const SizedBox(height: 10),
                const SkeletonLine(width: 180, height: 11),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Skeleton(
                        height: 46,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Skeleton(
                        height: 46,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const GallerySkeleton(count: 6),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class GallerySkeleton extends StatelessWidget {
  final int count;

  const GallerySkeleton({super.key, this.count = 9});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
      ),
      itemCount: count,
      itemBuilder: (_, _) => const Skeleton(
        width: double.infinity,
        height: double.infinity,
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
    );
  }
}

class CommentSkeleton extends StatelessWidget {
  const CommentSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonCircle(size: 36),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 110, height: 11),
                SizedBox(height: 8),
                SkeletonLine(height: 10),
                SizedBox(height: 6),
                SkeletonLine(width: 160, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CommentsSkeleton extends StatelessWidget {
  final int count;

  const CommentsSkeleton({super.key, this.count = 4});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [for (var i = 0; i < count; i++) const CommentSkeleton()],
    );
  }
}

class NotificationSkeleton extends StatelessWidget {
  const NotificationSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Row(
        children: [
          SkeletonCircle(size: 40),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 140, height: 12),
                SizedBox(height: 8),
                SkeletonLine(height: 10),
                SizedBox(height: 6),
                SkeletonLine(width: 110, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ListTileSkeleton extends StatelessWidget {
  const ListTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Row(
        children: [
          SkeletonCircle(size: 40),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 130, height: 12),
                SizedBox(height: 8),
                SkeletonLine(width: 190, height: 10),
              ],
            ),
          ),
          SizedBox(width: 12),
          Skeleton(
            width: 52,
            height: 28,
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ],
      ),
    );
  }
}

class LocationDetailSkeleton extends StatelessWidget {
  const LocationDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Skeleton(height: 220, borderRadius: BorderRadius.circular(20)),
        const SizedBox(height: 14),
        const Skeleton(
          height: 112,
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        const SizedBox(height: 12),
        const Skeleton(
          height: 96,
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        const SizedBox(height: 24),
        const SkeletonLine(width: 140, height: 18),
        const SizedBox(height: 12),
        const CommentSkeleton(),
        const CommentSkeleton(),
        const CommentSkeleton(),
      ],
    );
  }
}

class ChatSkeleton extends StatelessWidget {
  const ChatSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Row(
          children: [
            const SkeletonCircle(size: 32),
            const SizedBox(width: 10),
            Skeleton(
              height: 58,
              width: 220,
              borderRadius: BorderRadius.circular(18),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerRight,
          child: Skeleton(
            height: 46,
            width: 180,
            borderRadius: BorderRadius.circular(18),
            style: SkeletonStyle.subtle,
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const SkeletonCircle(size: 32),
            const SizedBox(width: 10),
            Skeleton(
              height: 76,
              width: 240,
              borderRadius: BorderRadius.circular(18),
            ),
          ],
        ),
      ],
    );
  }
}
