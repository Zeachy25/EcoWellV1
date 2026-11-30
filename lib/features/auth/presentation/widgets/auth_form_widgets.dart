import 'package:flutter/material.dart';

import '../../../../core/theme/eco_colors.dart';
import '../../../../core/utils/responsive.dart';

/// The look of every text field on the sign-in pages: white fill, green
/// outline and a floating label.
InputDecoration authInputDecoration(
  BuildContext context,
  String label, {
  Widget? suffixIcon,
  String? helperText,
}) {
  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Responsive.radius(context, 14)),
    borderSide: BorderSide(color: color, width: width),
  );

  return InputDecoration(
    labelText: label,
    helperText: helperText,
    helperMaxLines: 2,
    helperStyle: TextStyle(
      color: context.eco.textSecondary,
      fontSize: Responsive.fontSize(context, 12),
    ),
    labelStyle: TextStyle(
      color: context.eco.textSecondary,
      fontSize: Responsive.fontSize(context, 14),
    ),
    floatingLabelStyle: TextStyle(
      color: const Color(0xFF2E8B57),
      fontSize: Responsive.fontSize(context, 14),
      fontWeight: FontWeight.w600,
    ),
    fillColor: context.eco.inputFill,
    filled: true,
    suffixIcon: suffixIcon,
    contentPadding: EdgeInsets.symmetric(
      horizontal: Responsive.size(context, 18),
      vertical: Responsive.size(context, 16),
    ),
    border: border(context.eco.inputBorder, 1.6),
    enabledBorder: border(context.eco.inputBorder, 1.6),
    focusedBorder: border(const Color(0xFF2E8B57), 2.0),
    errorBorder: border(Colors.red, 1.6),
    focusedErrorBorder: border(Colors.red, 2.0),
  );
}

/// Asks for a birthdate, starting at [current] or 25 years ago.
Future<DateTime?> showBirthdatePicker(BuildContext context, DateTime? current) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: current ?? DateTime(now.year - 25, now.month, now.day),
    firstDate: DateTime(1900),
    lastDate: now,
    helpText: 'Select your birthdate',
  );
}

/// A birthdate as shown in the form field, e.g. "1999-04-30".
String formatBirthdate(DateTime d) => d.toIso8601String().substring(0, 10);

/// The full-width green gradient button that submits a sign-in form.
/// Shows a spinner and ignores taps while [loading].
class AuthGradientButton extends StatelessWidget {
  const AuthGradientButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final bool loading;

  /// Null shows the button faded and not tappable.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(Responsive.radius(context, 14));
    final enabled = onPressed != null;
    return AnimatedOpacity(
      opacity: enabled || loading ? 1 : 0.45,
      duration: const Duration(milliseconds: 200),
      child: Container(
      width: double.infinity,
      height: Responsive.size(context, 54),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF75C19F), Color(0xFF1E5241)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E5241).withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: loading ? null : onPressed,
          borderRadius: radius,
          child: Center(
            child: loading
                ? SizedBox(
                    width: Responsive.size(context, 24),
                    height: Responsive.size(context, 24),
                    child: const CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 18),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
          ),
        ),
      ),
    ),
    );
  }
}
