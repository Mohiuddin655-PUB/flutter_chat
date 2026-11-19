import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002';

void main() {
  late MemoryRemote remote;
  late Chat chat;

  setUp(() async {
    remote = MemoryRemote();
    await Messaging.i.init(MessagingConfig(remote: remote));
    await Messaging.i.login(me);
    chat = (await Messaging.i.start(const Thread(you))).value!;
  });

  Future<Message> said(String words) async => ((await chat.send(TextMessage(words))) as SendDone).message;

  Future<void> theySend(MessageContent content, {String? root}) =>
      remote.send(Message(id: ChatIds.next(), threadId: chat.id, from: you, at: DateTime.now(), content: content, root: root), [me, you]);

  test('an edit changes the message and marks it edited', () async {
    final m = await said('helo');
    expect(await chat.edit(m.id, const TextMessage('hello')), isA<SendDone>());
    await settle();
    final shown = chat.messages.value.single;
    expect((shown.content as TextMessage).text, 'hello');
    expect(shown.editedAt, isNotNull);
  });

  test('only the sender edits or unsends a message', () async {
    await theySend(const TextMessage('theirs'));
    await settle();
    final theirs = chat.messages.value.single;
    expect(await chat.edit(theirs.id, const TextMessage('mine now')), isA<SendInvalid>());
    expect(await chat.unsend(theirs.id), isA<SendInvalid>());
    // Their own event on my message is not applied either.
    final mine = await said('mine');
    await theySend(EditMessage(mine.id, const TextMessage('changed by them')));
    await settle();
    expect((chat.messages.value.last.content as TextMessage).text, 'mine');
  });

  test('an unsent message shows as unsent, and is edited no more', () async {
    final m = await said('oops');
    expect(await chat.unsend(m.id), isA<SendDone>());
    await settle();
    expect(chat.messages.value.single.unsent, isTrue);
    expect(await chat.edit(m.id, const TextMessage('x')), isA<SendInvalid>());
  });

  test('reactions gather by emoji, each person once, and come off', () async {
    final m = await said('nice');
    await chat.react(m.id, '👍');
    await theySend(ReactionMessage(m.id, '👍'));
    await settle();
    expect(chat.messages.value.single.reactions['👍'], {me, you});
    expect(await chat.react(m.id, '👍'), isA<SendInvalid>());
    await chat.unreact(m.id, '👍');
    await settle();
    expect(chat.messages.value.single.reactions['👍'], {you});
  });

  test('events change neither the inbox\'s last line nor unread', () async {
    final m = await said('last line');
    await theySend(ReactionMessage(m.id, '😂'));
    await settle();
    final row = Messaging.i.inbox.chats.value.single;
    expect(row.preview, 'last line');
    expect(row.unread, 0);
  });

  test('a reply thread holds only its replies', () async {
    final root = await said('plan?');
    await chat.send(const TextMessage('sat'), root: root.id);
    await theySend(const TextMessage('sun'), root: root.id);
    await settle();
    expect(chat.replies(root.id).map((m) => (m.content as TextMessage).text), ['sat', 'sun']);
  });

  test('mentions: ids only, and not too many', () async {
    expect(await chat.send(const TextMessage('hey', mentions: [you])), isA<SendDone>());
    expect(await chat.send(const TextMessage('hey', mentions: ['not an id!'])), isA<SendInvalid>());
    expect(await chat.send(TextMessage('hey', mentions: [for (var n = 0; n < 51; n++) '${2000 + n}'])), isA<SendInvalid>());
  });

  test('messages that came are marked delivered, and the user\'s typing is seen', () async {
    final typing = <Set<String>>[];
    final sub = remote.watchTyping(chat.id).listen(typing.add);
    await theySend(const TextMessage('there?'));
    await settle();
    expect(chat.receipts.value[me]?.delivered, 1);
    chat.type();
    await settle();
    expect(typing.last, contains(me));
    await sub.cancel();
  });

  test('online, then gone', () async {
    final heard = <Map<String, ChatPresence>>[];
    final sub = Messaging.i.presence([me]).listen(heard.add);
    await Messaging.i.online();
    await settle();
    expect(heard.last[me]!.online, isTrue);
    await Messaging.i.offline();
    await settle();
    expect(heard.last[me]!.online, isFalse);
    await sub.cancel();
  });
}
