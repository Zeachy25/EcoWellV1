import 'package:flutter_riverpod/flutter_riverpod.dart';

/// True while the user is in the "reset password" flow (after entering the
/// reset code or opening the reset link). The router uses it to keep them
/// on the Reset Password screen instead of sending them to Home.
final passwordRecoveryProvider = NotifierProvider<PasswordRecovery, bool>(
  PasswordRecovery.new,
);

class PasswordRecovery extends Notifier<bool> {
  @override
  bool build() => false;

  void start() => state = true;

  void end() => state = false;
}
