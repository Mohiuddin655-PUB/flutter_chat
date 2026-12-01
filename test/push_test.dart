import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002';

void main() {
  late MemoryRemote remote;
  late ChatThread thread;

  setUp(() async {
    remote = MemoryRemote();
    await Messaging.init(MessagingConfig(remote: remote));
    await Messaging.i.login(me);
    thread = (await remote.pair(you, me)).value!;
    await settle();
  });

  Future<Message> theySend(MessageContent content) async =>
      (await remote.send(Message(id: ChatIds.next(), threadId: thread.id, from: you, at: DateTime.now(), content: content), [me, you])).value!;

  Map<String, Object?> pushOf(Message m) => ChatPush(threadId: thread.id, messageId: m.id, seq: m.seq).toData();

  test('the token is kept for the user, and goes at logout', () async {
    expect((await Messaging.i.token('phone-1', 'tok')).ok, isTrue);
    expect(remote.devices[me], {'phone-1': 'tok'});
    await Messaging.i.logout();
    expect(remote.devices[me], isEmpty);
  });

  test('a push brings its message onto the phone and says to show it', () async {
    final m = await theySend(const TextMessage('hi'));
    final notice = (await Messaging.i.push(pushOf(m))).value!;
    expect(notice.message.id, m.id);
    expect(notice.show, isTrue);
    expect(notice.mentioned, isFalse);
    expect(await Messaging.i.config.local.synced(me, thread.id), 1);
  });

  test('a mention is said', () async {
    final m = await theySend(const TextMessage('@me look', mentions: [me]));
    expect((await Messaging.i.push(pushOf(m))).value!.mentioned, isTrue);
  });

  test('nothing to show for the chat the user looks at, a muted one, or an event', () async {
    final open = (await Messaging.i.activate(thread.id)).value!;
    final first = await theySend(const TextMessage('seen here'));
    expect((await Messaging.i.push(pushOf(first))).value!.show, isFalse);
    Messaging.i.deactivate(open);
    await Messaging.i.inbox.mute(thread.id);
    final second = await theySend(const TextMessage('muted'));
    expect((await Messaging.i.push(pushOf(second))).value!.show, isFalse);
    await Messaging.i.inbox.unmute(thread.id);
    final event = await theySend(ReactionMessage(second.id, '👍'));
    expect((await Messaging.i.push(pushOf(event))).value!.show, isFalse);
  });

  test('another kind of push is not the chat\'s', () async {
    expect((await Messaging.i.push({'type': 'promo'})).value, isNull);
  });
}
