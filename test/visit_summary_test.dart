import 'package:ecowell/features/dashboard/data/visit_details.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VisitDetails.answersOf', () {
    test('reads q1 to q4 in order', () {
      expect(
        VisitDetails.answersOf({'q1': 3, 'q2': 1, 'q3': 2, 'q4': 3}),
        [3, 1, 2, 3],
      );
    });

    test('a missing answer means no answers', () {
      expect(VisitDetails.answersOf({'q1': 3, 'q2': 1, 'q3': 2}), isNull);
      expect(VisitDetails.answersOf(null), isNull);
    });
  });

  test('cards show only with their data', () {
    const none = VisitDetails();
    expect(none.hasAnswers, isFalse);
    expect(none.hasExercises, isFalse);
    const all = VisitDetails(
      preAnswers: [3, 1, 2, 3],
      postAnswers: [2, 3, 2, 1],
      breathing: 2,
      grounding: 0,
    );
    expect(all.hasAnswers, isTrue);
    expect(all.hasExercises, isTrue);
  });
}
