import 'package:flutter/material.dart';

/// [showModalBottomSheet] that always keeps its content above the phone's
/// navigation bar.
///
/// The app draws edge to edge, and `useSafeArea: true` only protects the
/// top of a sheet, so a button at the bottom of a sheet (Save changes,
/// Post, Done) could end up under the navigation bar. This adds the bottom
/// safe area to every sheet. When the keyboard is open the safe area is
/// already covered by the keyboard, so sheets that add room for the
/// keyboard (`viewInsets`) do not get a double gap.
///
/// Use this instead of [showModalBottomSheet] everywhere in the app.
Future<T?> showEcoSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool? showDragHandle,
  Color? backgroundColor,
  BoxConstraints? constraints,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor,
    constraints: constraints,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    builder: (sheetContext) => SafeArea(
      top: false,
      left: false,
      right: false,
      child: builder(sheetContext),
    ),
  );
}
