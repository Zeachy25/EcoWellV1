/// Table 2 of the paper: what a Stress Reduction Score means.
/// The score is the PSS-4 total before the visit minus the total after it
/// (each 0 to 16), so it runs from -16 to 16.
///
/// The ranges close the gaps of the paper's table (">8" and "<-4" left out
/// exactly 8 and -4): 8 or more, 4 to 7, 1 to 3, 0, -1 to -3, -4 or less.
enum StressBand {
  substantialImprovement(
    'Substantial improvement',
    'Marked reduction in perceived stress after the activity',
  ),
  moderateImprovement(
    'Moderate improvement',
    'Noticeable reduction in perceived stress',
  ),
  slightImprovement(
    'Slight improvement',
    'Small but positive change in perceived stress',
  ),
  noChange('No change', 'No measurable difference before and after'),
  slightDecline(
    'Slight decline',
    'Perceived stress increased slightly after the activity',
  ),
  notableDecline(
    'Notable decline',
    'Marked increase in perceived stress after the activity',
  );

  const StressBand(this.label, this.description);

  final String label;
  final String description;

  static StressBand of(int reductionScore) {
    if (reductionScore >= 8) return substantialImprovement;
    if (reductionScore >= 4) return moderateImprovement;
    if (reductionScore >= 1) return slightImprovement;
    if (reductionScore == 0) return noChange;
    if (reductionScore >= -3) return slightDecline;
    return notableDecline;
  }
}

/// PSS-4 total (0 to 16) from which stress counts as high after a visit.
///
/// EcoWell is not a diagnostic tool and PSS-4 has no official cut-off: 12
/// is the top quarter of the scale. Confirm this threshold with the
/// adviser and state it in Chapter 3 (plan item 10.4).
const kHighStressPostScore = 12;

/// True when the result screen should offer crisis and support contacts:
/// a high stress score after the visit, or a notable rise in stress.
bool needsSupportContacts({required int postScore, required int reduction}) =>
    postScore >= kHighStressPostScore ||
    StressBand.of(reduction) == StressBand.notableDecline;
