import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/pss4.dart';
import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../ai/presentation/ai_assets.dart';
import '../../community/domain/post_attachment.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../visit/domain/stress_band.dart';
import '../data/visit_details.dart';
import '../data/visit_place_times.dart';
import '../domain/dashboard_models.dart';

/// One finished green space visit, opened from Recent visits: where and
/// when, how the stress check-in changed, and a link to the place.
class VisitDetailScreen extends ConsumerWidget {
  const VisitDetailScreen({super.key, required this.visit});

  final VisitRecord visit;

  /// PSS-4 totals run from 0 to 16.
  static const _maxScore = 16;

  /// The place, by id when the dashboard sent one, otherwise by name.
  GreenSpace? _findPlace(List<GreenSpace> spaces) {
    final id = visit.placeId;
    for (final s in spaces) {
      if (id != null ? s.id == id : s.name == visit.placeName) return s;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final v = visit;
    final d = v.duration;
    final band = StressBand.of(v.reduction);
    final place = ref.watch(greenSpacesProvider).whenOrNull(data: _findPlace);

    final meta = [
      formatFullDate(v.entryTime),
      formatTime(v.entryTime),
      if (d != null) formatDuration(d.inSeconds.toDouble()),
    ].join(' · ');

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: eco.background,
        // One Column, not slivers: a scroll view paints its first sliver on
        // top, which hid the top of the result card under the banner. A
        // Column paints in order, so the card sits over the banner's edge.
        body: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                placeName: v.placeName,
                meta: meta,
                photoUrl: place?.photoUrl,
                onBack: () => context.pop(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Transform.translate(
                    offset: const Offset(0, -30),
                    child: _ResultCard(
                      visit: v,
                      band: band,
                      maxScore: _maxScore,
                    ),
                  ),
                  // Takes back the space the card was moved up by.
                  Transform.translate(
                    offset: const Offset(0, -16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (v.visitId case final id?) ...[
                          _SummaryDetails(visitId: id),
                          const SizedBox(height: 14),
                        ],
                        _TimelineCard(visit: v),
                      ],
                    ),
                  ),
                  if (place != null && v.visitId != null) ...[
                    // The timeline above is drawn 16 px higher than its
                    // slot, so this gap already looks 16 px tall.
                    FilledButton.icon(
                      onPressed: () => context.push(
                        '/post/new',
                        extra: VisitAttachment(
                          visitId: v.visitId!,
                          placeId: place.id,
                          place: place,
                          entryTime: v.entryTime,
                          minutes: d?.inMinutes ?? 0,
                          reduction: v.reduction,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Share this visit'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (place != null) ...[
                    OutlinedButton.icon(
                      onPressed: () =>
                          context.push('/location/${place.id}', extra: place),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        foregroundColor: AppColors.primaryGreen,
                        side: const BorderSide(
                          color: AppColors.primaryGreen,
                          width: 1.5,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.place_outlined),
                      label: const Text('View this place'),
                    ),
                  ],
                ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.placeName,
    required this.meta,
    required this.onBack,
    this.photoUrl,
  });

  final String placeName;
  final String meta;
  final VoidCallback onBack;

  /// The place's own photo; the drawn hills show while it loads, when the
  /// place has none, or offline.
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl?.trim() ?? '';
    return ColoredBox(
      color: AppColors.forestDark,
      child: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: _HillsPainter())),
          if (url.isNotEmpty) ...[
            Positioned.fill(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 300),
                placeholder: (_, _) => const SizedBox.shrink(),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            // Darkens the photo so the white text always reads.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x99000000),
                      Color(0x33000000),
                      Color(0xCC0D2E1F),
                    ],
                    stops: [0, 0.4, 1],
                  ),
                ),
              ),
            ),
          ],
          SafeArea(
            bottom: false,
            child: Padding(
              // Taller with a photo so more of the place shows.
              padding: EdgeInsets.fromLTRB(12, 8, 20, url.isEmpty ? 64 : 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: onBack,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                    ),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'VISIT SUMMARY',
                          style: TextStyle(
                            color: Color(0xFFB5D5C4),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          placeName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 27,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          meta,
                          style: const TextStyle(
                            color: AppColors.textOnDarkMuted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The stress change, in the same words as the visit result screen.
class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.visit,
    required this.band,
    required this.maxScore,
  });

  final VisitRecord visit;
  final StressBand band;
  final int maxScore;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final r = visit.reduction;
    final better = r > 0;
    final worse = r < 0;
    final color = better
        ? eco.accent
        : (worse ? AppColors.scoreLow : eco.textSecondary);
    final tileBg = better
        ? eco.mintLight
        : (worse
              ? AppColors.scoreLow.withValues(alpha: 0.12)
              : eco.surfaceMuted);
    final points = r.abs() == 1 ? 'point' : 'points';
    // Worded, not signed: the dashboard shows a drop in stress as "+5".
    final headline = better
        ? '$r $points lower'
        : worse
        ? '${-r} $points higher'
        : 'No change';

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: tileBg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  better
                      ? Icons.trending_down
                      : (worse ? Icons.trending_up : Icons.trending_flat),
                  color: color,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                    Text(
                      band.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: eco.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${band.description}.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: eco.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          _ScoreBar(
            label: 'When you arrived',
            score: visit.preScore,
            max: maxScore,
            color: AppColors.scoreModerate,
          ),
          const SizedBox(height: 12),
          _ScoreBar(
            label: 'When you left',
            score: visit.postScore,
            max: maxScore,
            color: better ? AppColors.mintGreen : color,
          ),
          const SizedBox(height: 12),
          Text(
            'Stress check-in score (PSS-4). Lower means less stress.',
            style: TextStyle(fontSize: 12, color: eco.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ScoreBar extends StatelessWidget {
  const _ScoreBar({
    required this.label,
    required this.score,
    required this.max,
    required this.color,
  });

  final String label;
  final int score;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Semantics(
      label: '$label: $score, ${StressLevel.of(score).label}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 13, color: eco.textSecondary),
                ),
              ),
              Text(
                // The score and its meaning, without "/ 16".
                '$score · ${StressLevel.of(score).label}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: eco.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: (score / max).clamp(0.0, 1.0)),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 12,
                color: color,
                backgroundColor: eco.surfaceMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Arrived (geofence), Start, time in nature, End visit, Left (geofence).
/// The time in nature runs from Start to End visit; arriving and leaving
/// are shown with hollow dots.
class _TimelineCard extends ConsumerWidget {
  const _TimelineCard({required this.visit});

  final VisitRecord visit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final d = visit.duration;
    final exit = visit.exitTime;
    final id = visit.visitId;
    final place = id == null
        ? null
        : ref.watch(visitPlaceTimesProvider(id)).value;
    final arrived = place?.arrived;
    final departed = place?.departed;
    final rows = [
      if (arrived != null)
        (AppColors.mintGreen, 'Arrived at the place', formatTime(arrived), true),
      (AppColors.mintGreen, 'Started visit', formatTime(visit.entryTime), false),
      if (d != null)
        (
          AppColors.jade,
          'Time in nature',
          formatDuration(d.inSeconds.toDouble()),
          false,
        ),
      if (exit != null)
        (AppColors.forestDark, 'Ended visit', formatTime(exit), false),
      if (departed != null)
        (AppColors.forestDark, 'Left the place', formatTime(departed), true),
    ];
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your visit',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: eco.greenInk,
            ),
          ),
          const SizedBox(height: 12),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Builder(
                    builder: (context) {
                      final color =
                          context.isDarkMode && row.$1 == AppColors.forestDark
                          ? eco.textSecondary
                          : row.$1;
                      return Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.only(left: 6, right: 14),
                        decoration: BoxDecoration(
                          color: row.$4 ? null : color,
                          border: row.$4
                              ? Border.all(color: color, width: 2)
                              : null,
                          shape: BoxShape.circle,
                        ),
                      );
                    },
                  ),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: TextStyle(fontSize: 14, color: eco.textPrimary),
                    ),
                  ),
                  Text(
                    row.$3,
                    style: TextStyle(fontSize: 14, color: eco.textSecondary),
                  ),
                ],
              ),
            ),
          if (arrived != null || departed != null) ...[
            const SizedBox(height: 8),
            Text(
              'Arriving and leaving come from your location. Time in nature '
              'runs from Start to End visit.',
              style: TextStyle(fontSize: 12, color: eco.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(24),
        border: context.isDarkMode ? Border.all(color: eco.cardBorder) : null,
        boxShadow: [
          BoxShadow(
            color: eco.shadowColor,
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Two soft hills and a sprout behind the header text.
class _HillsPainter extends CustomPainter {
  const _HillsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas
      ..drawCircle(Offset(w * 0.8, h * 0.26), 42, Paint()..color = AppColors.forestMid)
      ..drawPath(
        Path()
          ..moveTo(0, h * 0.72)
          ..cubicTo(w * 0.2, h * 0.56, w * 0.38, h * 0.63, w * 0.54, h * 0.7)
          ..cubicTo(w * 0.7, h * 0.78, w * 0.85, h * 0.6, w, h * 0.65)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = AppColors.forestMid,
      )
      ..drawPath(
        Path()
          ..moveTo(0, h * 0.86)
          ..cubicTo(w * 0.23, h * 0.77, w * 0.44, h * 0.82, w * 0.64, h * 0.87)
          ..cubicTo(w * 0.8, h * 0.9, w * 0.9, h * 0.85, w, h * 0.84)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = AppColors.primaryGreen,
      );
  }

  @override
  bool shouldRepaint(_HillsPainter old) => false;
}

/// Shown if the visit could not be passed to the details screen (for
/// example after the app was restored from the background).
class VisitNotFoundScreen extends StatelessWidget {
  const VisitNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'This visit could not be opened. Go back and tap it again.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// "Your answers" (the 4 questions when arriving and leaving) and "What you
/// did" (Breathing and Grounding), loaded for this visit. Each card only
/// shows when its data is there.
class _SummaryDetails extends ConsumerWidget {
  const _SummaryDetails({required this.visitId});

  final String visitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(visitDetailsProvider(visitId));
    final details = async.value;
    // "Your answers" shows right away (its answers stay folded until "Show"),
    // so the screen doesn't wait for the network before drawing it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (details?.aiSummary case final note?) ...[
          _VisitInsightCard(
            visitId: visitId,
            text: note,
            helpful: details!.aiHelpful,
          ),
          const SizedBox(height: 14),
        ],
        _AnswersCard(
          loading: async.isLoading && details == null,
          pre: details?.preAnswers,
          post: details?.postAnswers,
        ),
        if (details != null && details.hasExercises) ...[
          const SizedBox(height: 14),
          _ExercisesCard(
            breathing: details.breathing!,
            grounding: details.grounding!,
          ),
        ],
      ],
    );
  }
}

/// The assistant's note about the visit ("Visit insight"), with "Was this
/// helpful?" (saved with the visit, supabase/ai_nudges.sql).
class _VisitInsightCard extends StatefulWidget {
  const _VisitInsightCard({
    required this.visitId,
    required this.text,
    required this.helpful,
  });

  final String visitId;
  final String text;
  final bool? helpful;

  @override
  State<_VisitInsightCard> createState() => _VisitInsightCardState();
}

class _VisitInsightCardState extends State<_VisitInsightCard> {
  late bool? _helpful = widget.helpful;

  Future<void> _rate(bool helpful) async {
    final before = _helpful;
    setState(() => _helpful = helpful);
    try {
      await Supabase.instance.client.rpc(
        'rate_visit_summary',
        params: {'p_visit_id': widget.visitId, 'p_helpful': helpful},
      );
    } catch (e) {
      logDebug('Could not save the note rating: $e');
      if (mounted) setState(() => _helpful = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final green = context.isDarkMode
        ? const Color(0xFF3DD68C)
        : AppColors.primaryGreen;
    Widget thumb(bool up) {
      final selected = _helpful == up;
      return Semantics(
        button: true,
        selected: selected,
        label: up ? 'Helpful' : 'Not helpful',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _rate(up),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? green.withValues(alpha: 0.12) : null,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? green : eco.cardBorder),
            ),
            child: Icon(
              up ? Icons.thumb_up_alt_outlined : Icons.thumb_down_alt_outlined,
              size: 18,
              color: selected ? green : eco.textSecondary,
            ),
          ),
        ),
      );
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipOval(
                child: Image.asset(
                  AiAssets.icon,
                  width: 30,
                  height: 30,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.auto_awesome, color: green, size: 20),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '✦ VISIT INSIGHT',
                style: TextStyle(
                  fontSize: 11.5,
                  letterSpacing: 1,
                  fontWeight: FontWeight.w800,
                  color: green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            widget.text,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: eco.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                _helpful == null ? 'Was this helpful?' : 'Thanks for the feedback',
                style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
              ),
              const SizedBox(width: 10),
              thumb(true),
              const SizedBox(width: 8),
              thumb(false),
            ],
          ),
        ],
      ),
    );
  }
}

/// The 4 PSS-4 questions, short, with the answer on arrival and on leaving.
/// The answers start hidden; "Show" reveals them and "Hide" folds them away.
/// The card itself shows at once; [pre] and [post] arrive when loaded.
class _AnswersCard extends StatefulWidget {
  const _AnswersCard({required this.loading, this.pre, this.post});

  final bool loading;
  final List<int>? pre;
  final List<int>? post;

  @override
  State<_AnswersCard> createState() => _AnswersCardState();
}

class _AnswersCardState extends State<_AnswersCard> {
  bool _shown = false;

  /// Short forms of pss4Questions, in the same order.
  static const _short = [
    'Felt unable to control the important things',
    'Felt confident handling personal problems',
    'Felt things were going your way',
    'Felt difficulties piling up too high',
  ];

  /// Questions 2 and 3 are the positive ones: a higher answer is better.
  static const _positive = [false, true, true, false];

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your answers',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: eco.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'The same 4 questions, when you arrived and when you left',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: eco.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => setState(() => _shown = !_shown),
                style: TextButton.styleFrom(
                  foregroundColor: eco.accent,
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  _shown
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                ),
                label: Text(_shown ? 'Hide' : 'Show'),
              ),
            ],
          ),
          if (_shown) ...[
            const SizedBox(height: 4),
            if (widget.pre case final pre? when widget.post != null)
              for (var i = 0; i < _short.length; i++) ...[
                if (i > 0) Divider(height: 1, color: eco.cardBorder),
                _AnswerRow(
                  number: i + 1,
                  question: _short[i],
                  before: pre[i],
                  after: widget.post![i],
                  positive: _positive[i],
                ),
              ]
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: widget.loading
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Text(
                        'The answers for this visit could not be loaded.',
                        style: TextStyle(
                          fontSize: 13,
                          color: eco.textSecondary,
                        ),
                      ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AnswerRow extends StatelessWidget {
  const _AnswerRow({
    required this.number,
    required this.question,
    required this.before,
    required this.after,
    required this.positive,
  });

  final int number;
  final String question;
  final int before;
  final int after;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final better = positive ? after > before : after < before;
    final (tag, tagColor, tagFill) = before == after
        ? ('Same', eco.textSecondary, eco.surfaceMuted)
        : better
        ? ('Better', eco.accent, eco.mintLight)
        : (
            'Worse',
            AppColors.scoreLow,
            AppColors.scoreLow.withValues(alpha: 0.12),
          );
    String word(int v) =>
        v >= 0 && v < pssOptions.length ? pssOptions[v] : '–';

    Widget chip(String text, {required bool after}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: after ? eco.mintLight : eco.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: after ? eco.accent : eco.textSecondary,
        ),
      ),
    );

    return Semantics(
      label:
          '$number. $question. When you arrived: ${word(before)}. '
          'When you left: ${word(after)}. $tag.',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '$number. $question',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: eco.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tagFill,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: tagColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Text(
                  'Arrived',
                  style: TextStyle(fontSize: 12, color: eco.textSecondary),
                ),
                chip(word(before), after: false),
                Icon(Icons.arrow_forward, size: 14, color: eco.textTertiary),
                Text(
                  'Left',
                  style: TextStyle(fontSize: 12, color: eco.textSecondary),
                ),
                chip(word(after), after: true),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Breathing and Grounding: used during the visit, and how many times.
class _ExercisesCard extends StatelessWidget {
  const _ExercisesCard({required this.breathing, required this.grounding});

  final int breathing;
  final int grounding;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget tile(IconData icon, String name, int times) {
      final used = times > 0;
      final status = !used
          ? 'Not this time'
          : times == 1
          ? 'Used once'
          : 'Used $times times';
      return Expanded(
        child: Semantics(
          label: '$name: $status',
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: used ? eco.mintLight : eco.surfaceMuted,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: used ? eco.accent : eco.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (used) ...[
                      Icon(Icons.check, size: 15, color: eco.accent),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        status,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: used ? FontWeight.w700 : FontWeight.w500,
                          color: used ? eco.accent : eco.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What you did',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: eco.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              tile(Icons.air, 'Breathing', breathing),
              const SizedBox(width: 10),
              tile(Icons.spa_outlined, 'Grounding', grounding),
            ],
          ),
        ],
      ),
    );
  }
}