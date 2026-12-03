import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../domain/place_review.dart';
import 'review_widgets.dart';

/// The review form: overall stars, quiet level, tags and optional text.
///
/// Used as the last step of a visit and by "Edit" on the place page. With an
/// [existing] review the answers start filled in and the form says the new
/// answers replace the old ones (one review per person per place).
class PlaceReviewForm extends StatefulWidget {
  const PlaceReviewForm({
    super.key,
    required this.placeName,
    required this.onSubmit,
    this.existing,
    this.eyebrow,
    this.onKeepOld,
    this.busy = false,
  });

  final String placeName;
  final ValueChanged<ReviewInput> onSubmit;
  final PlaceReview? existing;

  /// Small line above the title, e.g. "VISIT COMPLETE · 32 MIN".
  final String? eyebrow;

  /// Shown as "Keep old" next to the main button when editing.
  final VoidCallback? onKeepOld;
  final bool busy;

  @override
  State<PlaceReviewForm> createState() => _PlaceReviewFormState();
}

class _PlaceReviewFormState extends State<PlaceReviewForm> {
  late int _rating = widget.existing?.rating ?? 0;
  late int _quiet = widget.existing?.quietLevel ?? 0;
  late final Set<String> _tags = {...?widget.existing?.tags};
  late final TextEditingController _text = TextEditingController(
    text: widget.existing?.body ?? '',
  );

  bool get _editing => widget.existing != null;
  bool get _ready => _rating > 0 && _quiet > 0 && !widget.busy;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    final body = _text.text.trim();
    widget.onSubmit(
      ReviewInput(
        rating: _rating,
        quietLevel: _quiet,
        tags: [
          for (final key in reviewTags.keys)
            if (_tags.contains(key)) key,
        ],
        body: body.isEmpty ? null : body,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final existing = widget.existing;
    final heading = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      color: eco.greenInk,
    );
    final optional = TextStyle(
      fontWeight: FontWeight.w500,
      color: eco.textTertiary,
    );

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              if (widget.eyebrow != null)
                Text(
                  widget.eyebrow!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: eco.accent,
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                _editing
                    ? 'Update your review'
                    : 'Review ${widget.placeName}',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: eco.greenInk,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                existing != null
                    ? 'You reviewed this place ${timeAgo(existing.updatedAt)}. '
                          'Your new answers replace the old ones.'
                    : 'Only visitors can review, so others can trust it.',
                style: TextStyle(height: 1.4, color: eco.textSecondary),
              ),
              if (_editing) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: eco.orangeLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, size: 18, color: eco.warningText),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'One review per person. Editing keeps your place '
                          'in the count.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: eco.warningText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text('How was your visit?', style: heading),
              const SizedBox(height: 6),
              _StarPicker(
                value: _rating,
                enabled: !widget.busy,
                onChanged: (v) => setState(() => _rating = v),
              ),
              const SizedBox(height: 20),
              Text('How quiet was it?', style: heading),
              const SizedBox(height: 10),
              _QuietPicker(
                value: _quiet,
                enabled: !widget.busy,
                onChanged: (v) => setState(() => _quiet = v),
              ),
              SizedBox(
                height: 28,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _quiet == 0
                        ? ''
                        : '${quietLevelLabels[_quiet - 1]} — '
                              '${quietLevelHints[_quiet - 1].toLowerCase()}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: eco.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(
                  text: 'What helped you relax? ',
                  children: [TextSpan(text: '(optional)', style: optional)],
                ),
                style: heading,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(:key, :value) in reviewTags.entries)
                    FilterChip(
                      label: Text(value),
                      selected: _tags.contains(key),
                      onSelected: widget.busy
                          ? null
                          : (on) => setState(
                              () => on ? _tags.add(key) : _tags.remove(key),
                            ),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Text.rich(
                TextSpan(
                  text: 'Write a review ',
                  children: [TextSpan(text: '(optional)', style: optional)],
                ),
                style: heading,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _text,
                enabled: !widget.busy,
                minLines: 3,
                maxLines: 6,
                maxLength: reviewMaxLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'What was it like? Tips for the next visitor…',
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Row(
              children: [
                if (_editing && widget.onKeepOld != null) ...[
                  OutlinedButton(
                    onPressed: widget.busy ? null : widget.onKeepOld,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 54),
                    ),
                    child: const Text('Keep old'),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: _ready ? _submit : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                    ),
                    child: widget.busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_editing ? 'Update review' : 'Post review'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Five tappable gold stars and the word for the choice.
class _StarPicker extends StatelessWidget {
  const _StarPicker({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: '$i ${i == 1 ? 'star' : 'stars'}: ${overallLabels[i - 1]}',
            iconSize: 38,
            visualDensity: VisualDensity.compact,
            onPressed: enabled ? () => onChanged(i) : null,
            icon: Icon(
              Icons.star_rounded,
              color: i <= value ? AppColors.amberRating : context.eco.cardBorder,
            ),
          ),
        const SizedBox(width: 6),
        if (value > 0)
          Text(
            overallLabels[value - 1],
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: context.eco.warningText,
            ),
          ),
      ],
    );
  }
}

/// Five sound-level buttons, Very noisy → Very quiet.
class _QuietPicker extends StatelessWidget {
  const _QuietPicker({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Row(
      children: [
        for (var level = 1; level <= 5; level++) ...[
          if (level > 1) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              selected: level == value,
              button: true,
              child: Material(
                color: level == value ? eco.mintLight : eco.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: level == value
                        ? AppColors.primaryGreen
                        : eco.cardBorder,
                    width: level == value ? 2 : 1.5,
                  ),
                ),
                child: InkWell(
                  customBorder: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: enabled ? () => onChanged(level) : null,
                  child: SizedBox(
                    height: 76,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          quietLevelIcon(level),
                          size: 22,
                          color: level == value
                              ? eco.accent
                              : eco.textSecondary,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          quietLevelLabels[level - 1],
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            color: eco.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens the form on its own page to edit [existing] outside a visit.
/// Returns the new answers, or null when the person backed out.
Future<ReviewInput?> openReviewEditor(
  BuildContext context, {
  required String placeName,
  required PlaceReview existing,
  required Future<void> Function(ReviewInput input) save,
}) {
  return Navigator.of(context).push<ReviewInput>(
    MaterialPageRoute(
      builder: (_) => _ReviewEditorPage(
        placeName: placeName,
        existing: existing,
        save: save,
      ),
    ),
  );
}

class _ReviewEditorPage extends StatefulWidget {
  const _ReviewEditorPage({
    required this.placeName,
    required this.existing,
    required this.save,
  });

  final String placeName;
  final PlaceReview existing;
  final Future<void> Function(ReviewInput input) save;

  @override
  State<_ReviewEditorPage> createState() => _ReviewEditorPageState();
}

class _ReviewEditorPageState extends State<_ReviewEditorPage> {
  bool _busy = false;

  Future<void> _save(ReviewInput input) async {
    setState(() => _busy = true);
    try {
      await widget.save(input);
      if (mounted) Navigator.of(context).pop(input);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'update your review')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.placeName)),
      body: PlaceReviewForm(
        placeName: widget.placeName,
        existing: widget.existing,
        busy: _busy,
        onSubmit: _save,
        onKeepOld: () => Navigator.of(context).pop(),
      ),
    );
  }
}
