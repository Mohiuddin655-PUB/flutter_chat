import 'dart:convert';

import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002', them = '1003';

/// A stand-in cipher for the tests (not encryption): the content's JSON, reversed, in base64.
class ToyCipher extends ChatCipher {
  ToyCipher(this.covered);

  final Set<String> covered;
  bool keyless = false;

  @override
  bool covers(String threadId) => covered.contains(threadId);

  @override
  Future<SealedMessage> seal(String threadId, List<String> members, MessageContent content) async =>
      SealedMessage('toy1', base64.encode(utf8.encode(jsonEncode(content.toJson())).reversed.toList()), quiet: content.silent);

  @override
  Future<MessageContent?> open(String threadId, SealedMessage sealed) async {
    if (keyless) return null;
    final json = jsonDecode(utf8.decode(base64.decode(sealed.data).reversed.toList()));
    return MessageContent.parse(json, const ChatLimits());
  }
}

void main() {
  late MemoryRemote remote;
  late ToyCipher cipher;
  late Chat chat;

  setUp(() async {
    remote = MemoryRemote();
    final thread = (await remote.pair(me, you)).value!;
    cipher = ToyCipher({thread.id});
    await Messaging.init(MessagingConfig(remote: remote, cipher: cipher));
    await Messaging.i.login(me);
    chat = (await Messaging.i.activate(thread.id)).value!;
  });

  Future<void> theySendSealed(MessageContent content) async => remote.send(
    Message(id: ChatIds.next(), threadId: chat.id, from: you, at: DateTime.now(), content: await cipher.seal(chat.id, [me, you], content)),
    [me, you],
  );

  test('the server keeps only sealed words; the phone shows them open', () async {
    await chat.send(const TextMessage('secret'));
    await settle();
    final onServer = (await remote.since(chat.id, 0, limit: 10)).value!.items.single;
    expect(onServer.content, isA<SealedMessage>());
    expect(jsonEncode(onServer.toJson()), isNot(contains('secret')));
    expect((chat.messages.value.single.content as TextMessage).text, 'secret');
    expect((await remote.inbox(you, limit: 30)).value!.items.single.preview, isEmpty);
  });

  test('a sealed message that comes is opened, and found by search', () async {
    await theySendSealed(const TextMessage('meet at noon'));
    await settle();
    expect((chat.messages.value.single.content as TextMessage).text, 'meet at noon');
    expect((await Messaging.i.search('noon')).value, hasLength(1));
  });

  test('a sealed event stays silent for the server and applies once opened', () async {
    final sent = (await chat.send(const TextMessage('hi'))) as SendDone;
    await theySendSealed(ReactionMessage(sent.message.id, '❤️'));
    await settle();
    expect(chat.messages.value.single.reactions['❤️'], {you});
    expect((await remote.inbox(me, limit: 30)).value!.items.single.unread, 0);
  });

  test('one that can\'t be opened stays sealed', () async {
    cipher.keyless = true;
    await theySendSealed(const TextMessage('no key'));
    await settle();
    expect(chat.messages.value.single.content, isA<SealedMessage>());
  });

  test('a chat the cipher doesn\'t cover goes as it is', () async {
    final other = (await Messaging.i.start(const Thread(them))).value!;
    await other.send(const TextMessage('plain'));
    final onServer = (await remote.since(other.id, 0, limit: 10)).value!.items.single;
    expect((onServer.content as TextMessage).text, 'plain');
  });
}
