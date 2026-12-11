import 'package:ecowell/features/ai/data/ai_inbox.dart';
import 'package:ecowell/features/ai/domain/ai_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AiMessage _m(String id, String text) => AiMessage(
  id: id,
  role: AiRole.assistant,
  content: text,
  createdAt: DateTime(2026, 12, 9, 8),
  kind: AiMessageKind.suggestion,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a message written first: preview once, count stays until read', () {
    final inbox = AiInbox();
    inbox.receive([_m('a', 'Try Capitol Park'), _m('b', 'It is quiet')]);
    expect(inbox.unread, 1, reason: 'two short messages count once');
    expect(inbox.preview, 'Try Capitol Park');

    inbox.previewShown();
    expect(inbox.preview, isNull);
    expect(inbox.unread, 1);

    inbox.receive([_m('c', 'Your stress check came out Low')]);
    expect(inbox.unread, 2);

    inbox.chatOpened();
    expect(inbox.unread, 0);
    expect(inbox.preview, isNull);
  });

  test('while the chat is open, messages go to the chat, not the bubble',
      () async {
    final inbox = AiInbox()..chatOpened();
    final got = <List<AiMessage>>[];
    final sub = inbox.forChat.listen(got.add);
    inbox.receive([_m('a', 'Hello')]);
    await Future<void>.delayed(Duration.zero);
    expect(got, hasLength(1));
    expect(inbox.unread, 0);
    await sub.cancel();
  });

  test('a stress check message keeps its score and buttons', () {
    final m = AiMessage.fromJson({
      'id': 'x',
      'role': 'assistant',
      'content': 'Your stress check came out Moderate (9).',
      'created_at': '2026-12-09T00:12:00Z',
      'action': 'breathing',
      'kind': 'stress_check',
      'meta': {
        'place_id': 'p1',
        'place_name': 'Capitol Park',
        'replies': ['Thanks!'],
        'check': {'score': 9, 'level': 'Moderate', 'usual': 6},
      },
    });
    expect(m.kind, AiMessageKind.stressCheck);
    expect(m.action, AiAction.breathing);
    expect(m.placeId, 'p1');
    expect(m.replies, ['Thanks!']);
    expect(m.check?['usual'], 6);
    // Saved on the phone and read back the same.
    final again = AiMessage.fromJson(m.toJson());
    expect(again.kind, AiMessageKind.stressCheck);
    expect(again.check?['score'], 9);
  });
}
