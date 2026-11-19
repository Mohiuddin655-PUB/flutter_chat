import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002', them = '1003';

void main() {
  late MemoryRemote remote;
  late Chat chat;

  setUp(() async {
    remote = MemoryRemote();
    await Messaging.init(MessagingConfig(remote: remote));
    await Messaging.i.login(me);
    chat = (await Messaging.i.start(const Thread(you))).value!;
  });

  Future<Message> said(String words, {Duration? expires}) async => ((await chat.send(TextMessage(words), expires: expires)) as SendDone).message;

  test('a pin shows for everyone, and comes off', () async {
    final m = await said('remember this');
    expect(await chat.pin(m.id), isA<SendDone>());
    await settle();
    expect(chat.pinned.single.id, m.id);
    expect(await chat.pin(m.id), isA<SendInvalid>());
    expect(await chat.unpin(m.id), isA<SendDone>());
    await settle();
    expect(chat.pinned, isEmpty);
  });

  test('a forward goes to another chat, marked, its files copied', () async {
    final photo = (await chat.send(const ImageMessage([ChatFile(local: '/photo.jpg', size: 10, type: 'image/jpeg', width: 640, height: 480, blurhash: 'LKO2')]))) as SendDone;
    final other = (await Messaging.i.create(const Thread(them))).value!;
    expect(await chat.forward(photo.message.id, other.id), isA<SendDone>());
    final sent = (await remote.since(other.id, 0, limit: 10)).value!.items.single;
    expect(sent.forwarded, isTrue);
    final file = sent.content.files.single;
    expect(file.remote, isNot(photo.message.content.files.single.remote));
    expect((file.width, file.height, file.blurhash), (640, 480, 'LKO2'));
  });

  test('a disappearing message goes at its time', () async {
    await said('stays');
    await said('gone soon', expires: const Duration(milliseconds: 60));
    expect(chat.messages.value, hasLength(2));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect([for (final m in chat.messages.value) (m.content as TextMessage).text], ['stays']);
    expect(await chat.send(const TextMessage('x'), expires: Duration.zero), isA<SendInvalid>());
  });

  test('search on the server finds what this phone never kept', () async {
    await remote.send(Message(id: ChatIds.next(), threadId: chat.id, from: you, at: DateTime.now(), content: const TextMessage('old news')), [me, you]);
    expect((await Messaging.i.search('news', server: true)).value, hasLength(1));
  });

  test('search on this phone finds no unsent, old or expired words', () async {
    final gone = await said('secret plan');
    final old = await said('old words');
    await said('short lived', expires: const Duration(milliseconds: 30));
    await chat.unsend(gone.id);
    await chat.edit(old.id, const TextMessage('new words'));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    for (final words in ['secret', 'old', 'short']) {
      expect((await Messaging.i.search(words)).value, isEmpty, reason: words);
    }
    expect((await Messaging.i.search('new')).value!.single.id, old.id);
  });

  test('an unsent message keeps neither its words nor its files', () async {
    final m = await said('oops');
    await chat.unsend(m.id);
    await settle();
    final shown = chat.messages.value.single;
    expect(shown.unsent, isTrue);
    expect(shown.content, isA<RemovedMessage>());
  });

  test('a picture\'s size and blurhash survive the json', () {
    const f = ChatFile(remote: 'r', size: 1, type: 'image/png', width: 3, height: 4, blurhash: 'abc');
    final back = ChatFile.parse(f.toJson())!;
    expect((back.width, back.height, back.blurhash), (3, 4, 'abc'));
  });
}
