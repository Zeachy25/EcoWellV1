import 'dart:async';
import 'dart:io';

import 'package:ecowell/core/friendly_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('only real connection problems mention the connection', () {
    expect(
      friendlyError(const SocketException('Failed host lookup'), action: 'share'),
      contains('Check your connection'),
    );
    expect(
      friendlyError(TimeoutException('slow'), action: 'share'),
      contains('Check your connection'),
    );
  });

  test('a server error does not blame the connection', () {
    final message = friendlyError(
      const PostgrestException(message: 'boom', code: '500'),
      action: 'share',
    );
    expect(message, startsWith('Could not share.'));
    expect(message, isNot(contains('connection')));
  });

  test('Community sharing turned off is explained', () {
    final message = friendlyError(
      const PostgrestException(message: 'community_consent_required'),
      action: 'share',
    );
    expect(message, contains('Community sharing'));
  });

  test('a photo that is too large is explained', () {
    final message = friendlyError(
      StorageException('Payload too large', statusCode: '413'),
      action: 'share',
    );
    expect(message, contains('too large'));
  });
}
