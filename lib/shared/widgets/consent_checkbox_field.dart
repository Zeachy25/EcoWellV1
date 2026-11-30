import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../features/auth/data/consent_repository.dart';
import '../../features/auth/presentation/consent_screen.dart';

/// The sign-up consent: one checkbox, "I have read and agree to the Terms
/// and Privacy Policy." Ticking it (or tapping the link) opens the Privacy
/// and Consent page; the box is ticked only after "I Agree" there, with the
/// optional choices A and B made on that page. Put it inside a Form:
/// validate() fails until it is ticked.
class ConsentCheckboxField extends FormField<ConsentChoices> {
  ConsentCheckboxField({super.key, ValueChanged<ConsentChoices?>? onChanged})
    : super(
        validator: (v) => v == null ? 'You must agree to continue' : null,
        builder: (state) => _ConsentBody(state: state, onChanged: onChanged),
      );
}

class _ConsentBody extends StatefulWidget {
  const _ConsentBody({required this.state, this.onChanged});

  final FormFieldState<ConsentChoices> state;
  final ValueChanged<ConsentChoices?>? onChanged;

  @override
  State<_ConsentBody> createState() => _ConsentBodyState();
}

class _ConsentBodyState extends State<_ConsentBody> {
  late final TapGestureRecognizer _tap = TapGestureRecognizer()
    ..onTap = _open;

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  void _set(ConsentChoices? value) {
    widget.state.didChange(value);
    widget.onChanged?.call(value);
  }

  Future<void> _open() async {
    final choices = await ConsentScreen.open(
      context,
      initial:
          widget.state.value ??
          const ConsentChoices(community: false, ai: false),
    );
    // Closed without agreeing: keep what was there before.
    if (choices != null && mounted) _set(choices);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.state;
    final value = state.value;
    String onOff(bool v) => v ? 'On' : 'Off';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: value != null,
              // Ticking opens the policy; unticking needs nothing.
              onChanged: (v) {
                if (v == true) {
                  unawaited(_open());
                } else {
                  _set(null);
                }
              },
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text.rich(
                  TextSpan(
                    text: 'I have read and agree to the ',
                    children: [
                      TextSpan(
                        text: 'Terms and Privacy Policy',
                        style: TextStyle(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                        ),
                        recognizer: _tap,
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (value != null)
          Padding(
            padding: const EdgeInsets.only(left: 48, bottom: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Community Feed: ${onOff(value.community)} · '
                  'AI Assistant: ${onOff(value.ai)} · ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                InkWell(
                  onTap: _open,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'Change',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (state.hasError)
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              state.errorText!,
              style: TextStyle(color: scheme.error, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
