import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../domain/green_space.dart';
import 'location_details_view.dart';

class LocationDetailScreen extends StatelessWidget {
  const LocationDetailScreen({super.key, required this.space});

  final GreenSpace space;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: AppColors.forestDark,
        title: const Text('Location Details'),
      ),
      body: OrganicBackgroundCircles(child: LocationDetailsView(space: space)),
    );
  }
}
