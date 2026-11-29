import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../domain/run_models.dart';
import 'run_summary_view.dart';

/// What the user filled in on the Save Activity screen.
class RunSaveDetails {
  const RunSaveDetails({
    required this.type,
    required this.title,
    required this.description,
    required this.feeling,
    required this.privateNotes,
  });

  final RunActivityType type;
  final String title;
  final String description;
  final int? feeling;
  final String privateNotes;
}

/// Strava-style "Save Activity": name the walk, say how it went and how
/// it felt, add private notes, then save. "Resume" (top left, or the back
/// button) goes back to the paused recording.
class RunSaveView extends StatefulWidget {
  const RunSaveView({
    super.key,
    required this.draft,
    required this.saving,
    required this.onResume,
    required this.onSave,
    required this.onDiscard,
  });

  /// The run so far (the recorder is paused, not finished).
  final RunRecord draft;
  final bool saving;
  final VoidCallback onResume;
  final ValueChanged<RunSaveDetails> onSave;
  final Future<void> Function() onDiscard;

  @override
  State<RunSaveView> createState() => _RunSaveViewState();
}

class _RunSaveViewState extends State<RunSaveView> {
  late RunActivityType _type = widget.draft.type;
  late final _title = TextEditingController(
    text: defaultRunTitle(widget.draft.startedAt, widget.draft.type),
  );
  final _description = TextEditingController();
  final _notes = TextEditingController();
  int? _feeling;

  /// True once the user typed their own title, so switching Walk/Run no
  /// longer rewrites it.
  bool _titleEdited = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _changeType(RunActivityType? type) {
    if (type == null) return;
    setState(() {
      _type = type;
      if (!_titleEdited) {
        _title.text = defaultRunTitle(widget.draft.startedAt, type);
      }
    });
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    widget.onSave(
      RunSaveDetails(
        type: _type,
        title: _title.text,
        description: _description.text,
        feeling: _feeling,
        privateNotes: _notes.text,
      ),
    );
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this activity?'),
        content: const Text(
          'The route and stats will be deleted from this phone. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.scoreLow,
              minimumSize: const Size(0, 40),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true) await widget.onDiscard();
  }

  InputDecoration _field(String hint, {IconData? icon}) => InputDecoration(
    hintText: hint,
    prefixIcon: icon == null
        ? null
        : Icon(icon, size: 20, color: context.eco.textTertiary),
    filled: true,
    fillColor: context.eco.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.eco.cardBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.eco.cardBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final record = widget.draft.copyWith(type: _type);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: context.eco.background,
      appBar: AppBar(
        backgroundColor: context.eco.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        automaticallyImplyLeading: false,
        leadingWidth: 96,
        leading: TextButton(
          onPressed: widget.saving ? null : widget.onResume,
          child: Text(
            'Resume',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.eco.textPrimary,
            ),
          ),
        ),
        title: const Text(
          'Save Activity',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontWeight: FontWeight.w600),
            decoration: _field('Title').copyWith(counterText: ''),
            onChanged: (_) => _titleEdited = true,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field(
              "How'd it go? Share more about your "
              '${_type.label.toLowerCase()}',
            ).copyWith(counterText: ''),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<RunActivityType>(
            initialValue: _type,
            decoration: _field('Activity'),
            borderRadius: BorderRadius.circular(14),
            items: [
              for (final t in RunActivityType.values)
                DropdownMenuItem(
                  value: t,
                  child: Row(
                    children: [
                      Icon(t.icon, size: 20, color: AppColors.primaryGreen),
                      const SizedBox(width: 10),
                      Text(t.label),
                    ],
                  ),
                ),
            ],
            onChanged: widget.saving ? null : _changeType,
          ),
          const SizedBox(height: 16),
          RunSummaryView(record: record),
          const SizedBox(height: 24),
          Text(
            'Details',
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'How did that feel?',
            style: textTheme.bodyMedium?.copyWith(
              color: context.eco.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          _FeelingPicker(
            value: _feeling,
            onChanged: (v) => setState(() => _feeling = v),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field(
              'Jot down private notes here. Only you can see these.',
              icon: Icons.lock_outline,
            ).copyWith(counterText: ''),
          ),
          const SizedBox(height: 20),
          Center(
            child: TextButton(
              onPressed: widget.saving ? null : _confirmDiscard,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.scoreLow,
              ),
              child: const Text(
                'Discard Activity',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 56,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: widget.saving ? null : _submit,
              child: widget.saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save Activity'),
            ),
          ),
        ),
      ),
    );
  }
}

/// Five tappable moods, from drained to refreshed. Tap again to clear.
class _FeelingPicker extends StatelessWidget {
  const _FeelingPicker({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < runFeelingEmojis.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _FeelingChip(
              emoji: runFeelingEmojis[i],
              label: runFeelingLabels[i],
              selected: value == i + 1,
              onTap: () => onChanged(value == i + 1 ? null : i + 1),
            ),
          ),
        ],
      ],
    );
  }
}

class _FeelingChip extends StatelessWidget {
  const _FeelingChip({
    required this.emoji,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primaryGreen : context.eco.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: Material(
        color: selected ? context.eco.mintLight : context.eco.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.primaryGreen : context.eco.cardBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                AnimatedScale(
                  scale: selected ? 1.18 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: Text(emoji, style: const TextStyle(fontSize: 24)),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
