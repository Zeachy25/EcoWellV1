import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/crisis_contacts_card.dart';
import '../../ai/data/ai_inbox.dart';
import '../../ai/presentation/ai_assets.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../visit/presentation/pss_questionnaire.dart';
import '../data/stress_reminder.dart';
import '../data/stress_repository.dart';
import '../domain/stress_models.dart';
import 'stress_widgets.dart';

/// "Check my stress" from the + menu, the Dashboard or the Home reminder:
/// the same 4 PSS-4 questions as a visit, then the result compared with the
/// user's usual level and a few things that might help.
class StressCheckScreen extends ConsumerStatefulWidget {
  const StressCheckScreen({super.key});

  @override
  ConsumerState<StressCheckScreen> createState() => _StressCheckScreenState();
}

class _StressCheckScreenState extends ConsumerState<StressCheckScreen> {
  bool _saving = false;
  StressCheck? _result;

  /// Checks before this one, newest first (for "your usual").
  List<StressCheck> _previous = const [];

  Future<void> _submit(List<int> answers) async {
    if (_saving) return;
    setState(() => _saving = true);
    final repo = ref.read(stressRepositoryProvider);
    try {
      List<StressCheck> before = const [];
      try {
        before = await repo.fetchChecks();
      } catch (e) {
        logDebug('Previous stress checks not loaded: $e');
      }
      final saved = await repo.save(answers);
      await StressReminder.checkDone();
      // The assistant writes about the result; it pops out of its bubble
      // once the user is back (nothing here when AI features are off).
      unawaited(ref.read(aiNudgesProvider).afterStressCheck(saved.total));
      ref.invalidate(stressChecksProvider);
      if (!mounted) return;
      setState(() {
        _previous = before;
        _result = saved;
        _saving = false;
      });
    } catch (e) {
      logDebug('Stress check save error: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e, action: 'save your check'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      extendBodyBehindAppBar: result == null,
      backgroundColor: context.eco.background,
      appBar: AppBar(
        backgroundColor: result == null
            ? Colors.transparent
            : context.eco.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        title: result == null ? null : const Text('Your stress check'),
      ),
      body: result == null
          ? PssQuestionnaire(
              eyebrow: 'Stress check',
              title: 'How are you right now?',
              intro:
                  '4 quick questions, the same as your visit check-in. '
                  'Only you can see your answers.',
              submitLabel: 'See my result',
              busy: _saving,
              onSubmit: _submit,
            )
          : _Result(check: result, previous: _previous),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.check, required this.previous});

  final StressCheck check;
  final List<StressCheck> previous;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final usual = usualScore(previous);
    final all = [check, ...previous];
    final last7 = all.take(7).map((c) => c.total).toList().reversed.toList();
    final heavy = heavyStretch(all);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        24 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        Center(child: StressScoreRing(score: check.total)),
        const SizedBox(height: 10),
        Text(
          heavy
              ? "You've had a few heavy days"
              : compareToUsual(check.total, usual),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 21),
            fontWeight: FontWeight.w800,
            color: eco.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          heavy
              ? 'Your last 3 checks were heavy. You don\'t have to handle '
                    'this alone.'
              : usual == null
              ? 'Check again on other days to learn your usual level. '
                    'Lower means less stress.'
              : 'Your usual is about $usual. Lower means less stress.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 13.5),
            height: 1.45,
            color: eco.textSecondary,
          ),
        ),
        if (heavy) ...[
          const SizedBox(height: 16),
          const CrisisContactsCard(
            title: 'Talk to someone now',
            message:
                'Free and confidential, any time. If you are in danger, '
                'call 911.',
          ),
        ],
        if (last7.length >= 2) ...[
          const SizedBox(height: 16),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LAST ${last7.length} CHECKS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: eco.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                StressSparkline(scores: last7),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        Text(
          'What might help now',
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 16),
            fontWeight: FontWeight.w800,
            color: eco.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        _Suggestion(
          icon: Icons.air,
          title: 'Breathe for 1 minute',
          subtitle: 'An animated breathing guide',
          onTap: () => context.push('/activities/breathing'),
        ),
        const _QuietPlaceSuggestion(),
        _Suggestion(
          image: AiAssets.icon,
          title: 'Talk it through',
          subtitle: 'Chat with EcoWell AI',
          onTap: () => context.push('/ai'),
        ),
        const SizedBox(height: 14),
        Text(
          'This is a check-in, not a diagnosis.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: eco.textTertiary),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => context.pushReplacement('/stress-history'),
          child: const Text('See my stress history'),
        ),
      ],
    );
  }
}

/// The nearest place, preferring quiet ones (Quiet Score 4+), if places
/// and the location are known.
class _QuietPlaceSuggestion extends ConsumerWidget {
  const _QuietPlaceSuggestion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaces = ref.watch(greenSpacesProvider).value;
    final pos = ref.watch(userPositionProvider).value;
    if (spaces == null || spaces.isEmpty) return const SizedBox.shrink();

    double? dist(GreenSpace s) => pos == null
        ? null
        : Geolocator.distanceBetween(pos.latitude, pos.longitude, s.lat, s.lng);
    final quiet = spaces.where((s) => (s.quietScoreAvg ?? 0) >= 4).toList();
    final pool = quiet.isNotEmpty ? quiet : spaces;
    final sorted = [...pool]
      ..sort((a, b) {
        final da = dist(a), db = dist(b);
        if (da != null && db != null) return da.compareTo(db);
        return (b.quietScoreAvg ?? 0).compareTo(a.quietScoreAvg ?? 0);
      });
    final place = sorted.first;
    final d = dist(place);
    final meta = [
      if (d != null) formatDistance(d),
      if (place.quietScoreAvg != null && place.quietRatingCount > 0)
        'Quiet ${place.quietScoreAvg!.toStringAsFixed(1)}',
    ].join(' · ');

    return _Suggestion(
      photo: place.photoUrl,
      icon: Icons.park_outlined,
      title: 'Visit ${place.name}',
      subtitle: meta.isEmpty ? 'A calm place nearby' : meta,
      onTap: () => context.push<void>('/location/${place.id}', extra: place),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({
    this.icon,
    this.image,
    this.photo,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData? icon;
  final String? image;
  final String? photo;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget leading;
    if (photo != null && photo!.isNotEmpty) {
      leading = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: CachedNetworkImage(
          imageUrl: photo!,
          width: 46,
          height: 46,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => _iconBox(eco),
        ),
      );
    } else if (image != null) {
      leading = SizedBox(
        width: 46,
        height: 46,
        child: Image.asset(image!, fit: BoxFit.contain),
      );
    } else {
      leading = _iconBox(eco);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Card(
        padding: EdgeInsets.zero,
        child: ListTile(
          onTap: onTap,
          leading: leading,
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
    );
  }

  Widget _iconBox(EcoColors eco) => Container(
    width: 46,
    height: 46,
    decoration: BoxDecoration(
      color: eco.accent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon ?? Icons.spa_outlined, color: eco.accent),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(14)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: eco.cardBorder),
      ),
      child: child,
    );
  }
}
