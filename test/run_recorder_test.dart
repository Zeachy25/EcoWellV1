import 'package:ecowell/features/runs/data/run_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RunRecorder.isPlausibleStep', () {
    test('accepts walking and running speeds', () {
      // 1.4 m/s walk and 5 m/s run, 5 seconds between fixes.
      expect(
        RunRecorder.isPlausibleStep(7, const Duration(seconds: 5)),
        isTrue,
      );
      expect(
        RunRecorder.isPlausibleStep(25, const Duration(seconds: 5)),
        isTrue,
      );
    });

    test('accepts exactly the maximum speed', () {
      expect(
        RunRecorder.isPlausibleStep(60, const Duration(seconds: 5)),
        isTrue,
      );
    });

    test('ignores a GPS jump', () {
      // 300 m in 5 s = 60 m/s.
      expect(
        RunRecorder.isPlausibleStep(300, const Duration(seconds: 5)),
        isFalse,
      );
      expect(
        RunRecorder.isPlausibleStep(61, const Duration(seconds: 5)),
        isFalse,
      );
    });

    test('a long gap (pause, app restart) makes a far point plausible', () {
      expect(
        RunRecorder.isPlausibleStep(400, const Duration(minutes: 2)),
        isTrue,
      );
    });

    test('a fix at the same time or earlier is never plausible', () {
      expect(RunRecorder.isPlausibleStep(10, Duration.zero), isFalse);
      expect(
        RunRecorder.isPlausibleStep(10, const Duration(seconds: -3)),
        isFalse,
      );
    });
  });
}
