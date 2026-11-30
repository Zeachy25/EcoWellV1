import 'package:flutter/material.dart';

import '../../../shared/widgets/place_search_field.dart';

/// Text typed in the Home search bar.
/// The places list on the Home screen listens to this value.
final ValueNotifier<String> homeSearchQuery = ValueNotifier<String>('');

/// Search bar for the Home header: the shared [PlaceSearchField] in its
/// dark style, writing to [homeSearchQuery].
class HomeSearchBar extends StatelessWidget {
  const HomeSearchBar({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceSearchField(
      query: homeSearchQuery,
      style: PlaceSearchStyle.onDark,
    );
  }
}
