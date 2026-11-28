import 'package:ecowell/features/home/data/greeting_welcome_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  });

  test('plays welcome once for a newly created account', () async {
    await GreetingWelcomeStorage.markPending('user-1');
    expect(await GreetingWelcomeStorage.shouldPlayWelcome('user-1'), isTrue);
    expect(await GreetingWelcomeStorage.shouldPlayWelcome('user-1'), isFalse);
  });

  test(
    'defaults to welcomeback for accounts without a pending marker',
    () async {
      expect(await GreetingWelcomeStorage.shouldPlayWelcome('user-2'), isFalse);
      expect(await GreetingWelcomeStorage.shouldPlayWelcome(''), isFalse);
    },
  );

  test(
    'seeds recent accounts as new and older accounts as returning',
    () async {
      await GreetingWelcomeStorage.seedFromAccount(
        'new-user',
        DateTime.now().subtract(const Duration(minutes: 2)),
      );
      await GreetingWelcomeStorage.seedFromAccount(
        'old-user',
        DateTime.now().subtract(const Duration(days: 2)),
      );
      expect(
        await GreetingWelcomeStorage.shouldPlayWelcome('new-user'),
        isTrue,
      );
      expect(
        await GreetingWelcomeStorage.shouldPlayWelcome('old-user'),
        isFalse,
      );
    },
  );
}
