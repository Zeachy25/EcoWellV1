part of 'user_profile_screen.dart';

// Small widgets of the profile screen.

/// Full-screen state used when the profile id is unknown.
class _ProfileMessage extends StatelessWidget {
  const _ProfileMessage({
    required this.icon,
    required this.text,
    this.buttonLabel,
    this.onPressed,
  });

  final IconData icon;
  final String text;
  final String? buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.mintGreen),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (buttonLabel != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onPressed, child: Text(buttonLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class _RoundCameraButton extends StatelessWidget {
  const _RoundCameraButton({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.eco.surface,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            Icons.camera_alt_outlined,
            size: 20,
            color: context.eco.greenInkSoft,
          ),
        ),
      ),
    );
  }
}

/// Shown on a profile while offline: what is listed is the last copy that
/// was saved on the phone.
class _OfflineProfileNote extends StatelessWidget {
  const _OfflineProfileNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
      ),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.eco.orangeLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.streakOrange.withValues(alpha: 0.4),
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: AppColors.streakOrange),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'You are offline. Showing the last saved info.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
