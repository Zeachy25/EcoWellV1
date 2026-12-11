import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// A message that matches what actually went wrong, so people are not told
/// to "check your connection" when the internet is fine.
///
/// [action] finishes "Could not …", e.g. 'share' or 'save your profile'.
String friendlyError(Object error, {required String action}) {
  final text = error.toString().toLowerCase();

  // Really could not reach the server.
  if (error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is AuthRetryableFetchException ||
      text.contains('failed host lookup') ||
      text.contains('connection refused') ||
      text.contains('connection closed') ||
      text.contains('network is unreachable') ||
      text.contains('clientexception')) {
    return 'Could not $action. EcoWell could not reach the server. '
        'Check your connection and try again.';
  }

  // Community sharing (Consent A) is off.
  if (text.contains('community_consent_required')) {
    return 'Could not $action. Turn on Community sharing in Settings first.';
  }

  if (error is StorageException) {
    final code = error.statusCode ?? '';
    if (code == '413' || text.contains('too large') || text.contains('size')) {
      return 'Could not $action. The photo is too large. Try a smaller one.';
    }
    return 'Could not $action. The photo could not be uploaded. '
        'Please try again.';
  }

  if (error is AuthException) {
    return 'Could not $action. Please log in again.';
  }

  // The server answered but refused or failed.
  if (error is PostgrestException) {
    if (error.code == '42501') {
      return 'Could not $action. You are not allowed to do that.';
    }
    return 'Could not $action. Something went wrong on our side. '
        'Please try again in a moment.';
  }

  return 'Could not $action. Please try again.';
}
