import 'package:ecowell/features/navigation/domain/off_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one far fix is not enough to leave the route', () {
    final t = OffRouteTracker();
    expect(t.update(25, 8), isFalse);
    expect(t.onRoute, isTrue);
    expect(t.update(5, 8), isFalse); // back near the line: starts over
    expect(t.update(25, 8), isFalse);
    expect(t.onRoute, isTrue);
  });

  test('leaves after two fixes past 20 m', () {
    final t = OffRouteTracker();
    t.update(22, 8);
    expect(t.update(24, 8), isTrue);
    expect(t.onRoute, isFalse);
  });

  test('leaves at once when clearly far', () {
    final t = OffRouteTracker();
    expect(t.update(45, 8), isTrue);
    expect(t.onRoute, isFalse);
  });

  test('a poor fix needs a bigger distance', () {
    final t = OffRouteTracker();
    t.update(28, 30);
    t.update(28, 30);
    expect(t.onRoute, isTrue); // 28 m is inside a 30 m fix's error
  });

  test('returns after two fixes close to the line, not at the edge', () {
    final t = OffRouteTracker(onRoute: false);
    t.update(15, 8); // between "return" (12) and "leave" (20): stays off
    t.update(15, 8);
    expect(t.onRoute, isFalse);
    t.update(8, 8);
    expect(t.update(6, 8), isTrue);
    expect(t.onRoute, isTrue);
  });
}
