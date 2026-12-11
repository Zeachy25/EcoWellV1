import 'package:ecowell/core/router.dart';
import 'package:ecowell/features/activities/domain/activity_models.dart';
import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:flutter_test/flutter_test.dart';

const _park = GreenSpace(
  id: 'p1',
  name: 'Park',
  lat: 14.6,
  lng: 121.0,
  boundary: [],
);

const _activity = Activity(
  id: 'a1',
  type: 'breathing',
  title: 'Box breathing',
  description: '',
  durationSec: 60,
  steps: [],
);

String? go(
  String location, {
  bool loggedIn = true,
  bool recovery = false,
  Object? extra,
}) => redirectFor(
  location: location,
  extra: extra,
  loggedIn: loggedIn,
  passwordRecovery: recovery,
);

void main() {
  group('signed out', () {
    test('app pages send the user to log in', () {
      expect(go('/home', loggedIn: false), '/login');
      expect(go('/welcome', loggedIn: false), '/login');
      expect(go('/post/42', loggedIn: false), '/login');
      expect(go('/location/p1', loggedIn: false), '/login');
    });

    test('sign-in pages, splash and legal stay open', () {
      expect(go('/login', loggedIn: false), isNull);
      expect(go('/register', loggedIn: false), isNull);
      expect(go('/splash', loggedIn: false), isNull);
      expect(go('/legal', loggedIn: false), isNull);
    });

    test('the code screens need the email address', () {
      expect(go('/verify-email', loggedIn: false), '/login');
      expect(go('/verify-email', loggedIn: false, extra: 'a@b.c'), isNull);
      expect(go('/reset-code', loggedIn: false, extra: 'a@b.c'), isNull);
    });
  });

  group('signed in', () {
    test('sign-in pages send the user to the welcome transition', () {
      expect(go('/login'), '/welcome');
      expect(go('/register'), '/welcome');
      expect(go('/verify-email', extra: 'a@b.c'), '/welcome');
      expect(go('/onboarding'), '/welcome');
    });

    test('the welcome transition stays open', () {
      expect(go('/welcome'), isNull);
    });

    test('app pages stay open', () {
      expect(go('/home'), isNull);
      expect(go('/post/42'), isNull);
    });

    test('a place page opens with or without the place object', () {
      expect(go('/location/p1'), isNull);
      expect(go('/location/p1', extra: _park), isNull);
    });

    test('visit and directions need a place object', () {
      expect(go('/visit'), '/home');
      expect(go('/navigate'), '/home');
      expect(go('/visit', extra: _park), isNull);
      expect(go('/navigate', extra: _park), isNull);
    });

    test('the activity runner needs an activity', () {
      expect(go('/activity'), '/home');
      expect(go('/activity', extra: _activity), isNull);
    });
  });

  group('password recovery', () {
    test('every page leads to Reset Password', () {
      expect(go('/home', recovery: true), '/reset-password');
      expect(go('/login', loggedIn: false, recovery: true), '/reset-password');
      expect(go('/splash', recovery: true), '/reset-password');
    });

    test('Reset Password itself stays open', () {
      expect(go('/reset-password', recovery: true), isNull);
    });
  });
}
