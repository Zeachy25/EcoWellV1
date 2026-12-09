import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config.dart';
import '../../../core/constants/legal.dart';
import '../../../core/logger.dart';
import '../../../core/services/arrival_alert.dart';
import '../../../core/theme/theme_mode.dart';
import '../../../core/utils/auth_error.dart';
import '../../../shared/widgets/crisis_contacts_card.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../ai/data/ai_consent_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/data/consent_repository.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../tutorial/data/tour_request.dart';
import '../../tutorial/data/tutorial_storage.dart';

/// Settings (plan 10.8): account, reminders, AI consent, privacy, help,
/// app version, log out and delete account. Opened from the Home top bar.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  /// Clears the "seen" flags, goes back to Home, and starts the tour.
  Future<void> _replayTour(BuildContext context, WidgetRef ref) async {
    await TutorialStorage.reset();
    if (!context.mounted) return;
    ref.read(tourRequestProvider.notifier).request();
    context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _Header('Account'),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Change password'),
            onTap: () => _changePassword(context, ref),
          ),
          const _Header('Appearance'),
          const _ThemeModeTile(),
          const _Header('Reminders'),
          const _ReminderSettings(),
          const _ArrivalSoundTile(),
          // The same two choices, in the same words, as the Privacy and
          // Consent page.
          const _Header('Optional consents'),
          const _CommunityConsentTile(),
          const _AiConsentTile(),
          const _Header('Privacy and help'),
          ListTile(
            leading: const Icon(Icons.tour_outlined),
            title: const Text('Show app tour again'),
            subtitle: const Text('EcoWell AI shows you around, plus the tips'),
            onTap: () => _replayTour(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: const Text('Privacy policy and terms'),
            onTap: () => context.push('/legal'),
          ),
          ListTile(
            leading: Icon(
              Icons.support_agent,
              color: Theme.of(context).colorScheme.error,
            ),
            title: const Text('Need help now'),
            subtitle: const Text('Crisis and support hotlines'),
            onTap: () => showCrisisContactsSheet(context),
          ),
          if (kEvaluationFormUrl.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.rate_review_outlined),
              title: const Text('Evaluate EcoWell'),
              subtitle: const Text('Answer the ISO/IEC 25010 questionnaire'),
              onTap: () => launchUrl(
                Uri.parse(kEvaluationFormUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          const _Header('About'),
          const _VersionTile(),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: () => _logOut(context, ref),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_forever_outlined,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Delete account',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            subtitle: const Text('Removes your account and all your data'),
            onTap: () => _deleteAccount(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Password updated.')));
    }
  }

  Future<void> _logOut(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    ref.read(geofenceServiceProvider).stop();
    await ref.read(authRepositoryProvider).signOut();
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final geofence = ref.read(geofenceServiceProvider);
    final auth = ref.read(authRepositoryProvider);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('Deleting your account…')),
            ],
          ),
        ),
      ),
    );
    try {
      geofence.stop();
      await auth.deleteAccount();
      // Signed out now: the router moves to the login screen.
    } catch (e) {
      logDebug('Delete account failed: $e');
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Your account could not be deleted. Check your connection and '
            'try again.',
          ),
        ),
      );
    }
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

/// System Default / Light / Dark. Applies at once and is saved on the device.
class _ThemeModeTile extends ConsumerWidget {
  const _ThemeModeTile();

  static const _options = [
    (ThemeMode.system, 'System default', Icons.brightness_auto_outlined),
    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final current = _options.firstWhere((o) => o.$1 == mode);
    return ListTile(
      leading: Icon(current.$3),
      title: const Text('Theme'),
      subtitle: Text(current.$2),
      onTap: () => _pick(context, ref, mode),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, ThemeMode mode) async {
    final controller = ref.read(themeModeProvider.notifier);
    final picked = await showEcoSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: RadioGroup<ThemeMode>(
          groupValue: mode,
          onChanged: (m) => Navigator.pop(sheetContext, m),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (value, label, icon) in _options)
                RadioListTile<ThemeMode>(
                  value: value,
                  title: Text(label),
                  secondary: Icon(icon),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) await controller.set(picked);
  }
}

/// A chime and two buzzes when you arrive at a green space with the app
/// open (core/services/arrival_alert.dart).
class _ArrivalSoundTile extends ConsumerWidget {
  const _ArrivalSoundTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(arrivalSoundProvider);
    return SwitchListTile(
      secondary: const Icon(Icons.notifications_active_outlined),
      title: const Text('Arrival sound'),
      subtitle: const Text('A chime and a buzz when you reach a green space'),
      value: on.value ?? true,
      onChanged: on.isLoading
          ? null
          : (v) async {
              await ref.read(arrivalSoundProvider.notifier).set(v);
              // Let them hear it when turning it on.
              if (v) unawaited(ArrivalAlert.play());
            },
    );
  }
}

class _ReminderSettings extends ConsumerWidget {
  const _ReminderSettings();

  String _clock(BuildContext context, int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(reminderSettingsProvider);
    final s = async.value;
    if (s == null) {
      return const ListTile(title: Text('Loading…'));
    }
    final notifier = ref.read(reminderSettingsProvider.notifier);

    Future<void> pickQuiet({required bool start}) async {
      final current = start ? s.quietStartMinute : s.quietEndMinute;
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
        helpText: start ? 'Quiet hours start' : 'Quiet hours end',
      );
      if (t == null) return;
      final m = t.hour * 60 + t.minute;
      await notifier.save(
        start ? s.copyWith(quietStartMinute: m) : s.copyWith(quietEndMinute: m),
      );
    }

    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.alarm),
          title: const Text('Daily visit reminder'),
          subtitle: const Text('Around the time you usually visit'),
          value: s.daily,
          onChanged: (v) => notifier.save(s.copyWith(daily: v)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.local_fire_department_outlined),
          title: const Text('Streak reminder'),
          subtitle: const Text('When your streak would end tonight'),
          value: s.streak,
          onChanged: (v) => notifier.save(s.copyWith(streak: v)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.favorite_border),
          title: const Text('Gentle check-in'),
          subtitle: const Text('The day after a visit where stress went up'),
          value: s.followUp,
          onChanged: (v) => notifier.save(s.copyWith(followUp: v)),
        ),
        ListTile(
          leading: const Icon(Icons.bedtime_outlined),
          title: const Text('Quiet hours'),
          subtitle: Text(
            'No reminders from ${_clock(context, s.quietStartMinute)} '
            'to ${_clock(context, s.quietEndMinute)}',
          ),
          trailing: Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => pickQuiet(start: true),
                child: const Text('Start'),
              ),
              TextButton(
                onPressed: () => pickQuiet(start: false),
                child: const Text('End'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AiConsentTile extends ConsumerStatefulWidget {
  const _AiConsentTile();

  @override
  ConsumerState<_AiConsentTile> createState() => _AiConsentTileState();
}

class _AiConsentTileState extends ConsumerState<_AiConsentTile> {
  bool _saving = false;

  Future<void> _set(bool allowed) async {
    setState(() => _saving = true);
    final repo = ref.read(aiConsentRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.set(allowed: allowed);
      ref
        ..invalidate(aiConsentProvider)
        ..invalidate(consentStateProvider);
    } catch (e) {
      logDebug('Could not save AI consent: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final consent = ref.watch(aiConsentProvider);
    return SwitchListTile(
      secondary: const Icon(Icons.auto_awesome_outlined),
      title: const Text(kConsentBTitle),
      subtitle: const Text(kConsentBText),
      isThreeLine: true,
      value: consent.value ?? false,
      onChanged: consent.isLoading || _saving ? null : _set,
    );
  }
}

/// Optional Consent A. Off: posts, comments and My Day are hidden from
/// others (not deleted) and new ones are not allowed until it is on again.
class _CommunityConsentTile extends ConsumerStatefulWidget {
  const _CommunityConsentTile();

  @override
  ConsumerState<_CommunityConsentTile> createState() =>
      _CommunityConsentTileState();
}

class _CommunityConsentTileState extends ConsumerState<_CommunityConsentTile> {
  bool _saving = false;

  Future<void> _set(bool allowed) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!allowed) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Turn off Community sharing?'),
          content: const Text(
            'Your posts, comments and My Day will be hidden from other '
            'users. Nothing is deleted: turn this on again to show them. '
            'You can still read the feed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Turn off'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(consentRepositoryProvider).setCommunity(allowed);
      ref.invalidate(consentStateProvider);
    } catch (e) {
      logDebug('Could not save Consent A: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(consentStateProvider);
    final value = state.value;
    return SwitchListTile(
      secondary: const Icon(Icons.groups_outlined),
      title: const Text(kConsentATitle),
      subtitle: const Text(kConsentAText),
      value: value?.community ?? false,
      // Disabled until loaded (or when supabase/consents.sql is missing).
      onChanged: state.isLoading || value == null || _saving ? null : _set,
    );
  }
}

class _VersionTile extends StatelessWidget {
  const _VersionTile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snap) {
        final info = snap.data;
        return ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('App version'),
          subtitle: Text(
            info == null ? '…' : '${info.version} (build ${info.buildNumber})',
          ),
        );
      },
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).updatePassword(_password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change password'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
              validator: (v) => (v == null || v.length < 8)
                  ? 'Use at least 8 characters'
                  : null,
            ),
            TextFormField(
              controller: _confirm,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm password'),
              validator: (v) =>
                  v != _password.text ? 'The passwords do not match' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    );
  }
}

/// Deleting needs the word DELETE typed exactly, so it cannot happen by a
/// stray tap.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _word.text.trim() == 'DELETE';
    return AlertDialog(
      title: const Text('Delete your account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This permanently deletes your profile, visits, stress scores, '
            'runs, posts, comments, stories and photos. It cannot be undone.',
          ),
          const SizedBox(height: 12),
          const Text('Type DELETE to confirm.'),
          TextField(
            controller: _word,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: ready ? () => Navigator.pop(context, true) : null,
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
