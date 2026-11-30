import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/eco_colors.dart';
import '../../core/utils/responsive.dart';

/// How the search field is painted.
enum PlaceSearchStyle {
  /// Translucent white on a dark green header (Home).
  onDark,

  /// White pill with a shadow, floating on a map or a light page (Map).
  onLight,
}

/// The place search box used by Home and Map. Typing writes to [query];
/// the screen that owns [query] decides what to do with it (Home searches
/// with a short delay, Map filters straight away). Matching itself lives in
/// `features/map/domain/place_search.dart`.
class PlaceSearchField extends StatefulWidget {
  const PlaceSearchField({
    super.key,
    required this.query,
    this.style = PlaceSearchStyle.onLight,
    this.hintText = 'Search places...',
  });

  final ValueNotifier<String> query;
  final PlaceSearchStyle style;
  final String hintText;

  @override
  State<PlaceSearchField> createState() => _PlaceSearchFieldState();
}

class _PlaceSearchFieldState extends State<PlaceSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query.value,
  );

  @override
  void initState() {
    super.initState();
    widget.query.addListener(_syncController);
  }

  @override
  void didUpdateWidget(PlaceSearchField old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      old.query.removeListener(_syncController);
      widget.query.addListener(_syncController);
      _syncController();
    }
  }

  @override
  void dispose() {
    widget.query.removeListener(_syncController);
    _controller.dispose();
    super.dispose();
  }

  /// Keeps the text in step when the owner clears or sets the query.
  void _syncController() {
    final value = widget.query.value;
    if (_controller.text == value) return;
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _clear() {
    _controller.clear();
    widget.query.value = '';
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.style == PlaceSearchStyle.onDark;
    final fg = dark ? Colors.white : context.eco.textPrimary;
    final muted = dark ? Colors.white70 : context.eco.textSecondary;

    return Container(
      height: Responsive.size(context, dark ? 40 : 48),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.18)
            : context.eco.surface,
        borderRadius: BorderRadius.circular(dark ? 20 : 24),
        boxShadow: dark ? null : context.eco.cardShadow,
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: _controller,
        onChanged: (v) => widget.query.value = v,
        textInputAction: TextInputAction.search,
        cursorColor: dark ? Colors.white : AppColors.primaryGreen,
        style: TextStyle(
          color: fg,
          fontSize: Responsive.fontSize(context, dark ? 13 : 15),
        ),
        decoration: InputDecoration(
          hintText: widget.hintText,
          hintStyle: TextStyle(
            color: muted,
            fontSize: Responsive.fontSize(context, dark ? 13 : 15),
          ),
          prefixIcon: Icon(Icons.search, color: muted, size: 20),
          suffixIcon: ValueListenableBuilder<String>(
            valueListenable: widget.query,
            builder: (_, q, _) => q.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(Icons.close, color: muted, size: 18),
                    onPressed: _clear,
                  ),
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            vertical: Responsive.size(context, dark ? 11 : 14),
          ),
        ),
      ),
    );
  }
}
