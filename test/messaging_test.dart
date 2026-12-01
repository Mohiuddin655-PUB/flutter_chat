import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets the streams and timers of one step settle.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002', them = '1003';

class Mask extends ChatMiddleware {
  @override
  MessageContent? beforeSend(String threadId, MessageContent content) =>
      content is TextMessage && content.text.contains('bad') ? null : content;

  @override
  Message? onReceive(Message message) => message.content is TextMessage && (message.content as TextMessage).text == 'hidden' ? null : message;
}

void main() {
  late MemoryRemote remote;
  late MemoryBlocks blocks;
  late MemoryReports reports;

  setUp(() async {
    remote = MemoryRemote();
    blocks = MemoryBlocks();
    reports = MemoryReports();
    await Messaging.init(MessagingConfig(remote: remote, blocks: blocks, reports: reports, middleware: [Mask()]));
    await Messaging.i.login(me);
  });

  Future<Chat> thread() async => (await Messaging.i.start(const Thread(you))).value!;

  test('a thread is one per pair, whoever starts it', () async {
    final a = await thread();
    final b = await remote.pair(you, me);
    expect(b.value!.id, a.id);
    expect(a.info.value.kind, ChatKind.thread);
  });

  test('a message goes, gets its seq, and the other has it unread', () async {
    final chat = await thread();
    final sent = await chat.send(const TextMessage('hello'));
    expect(sent, isA<SendDone>());
    expect((sent as SendDone).message.seq, 1);
    await settle();
    expect(chat.messages.value.single.status, MessageStatus.sent);
    final theirs = (await remote.inbox(you, limit: 30)).value!.items.single;
    expect(theirs.unread, 1);
    expect(theirs.preview, 'hello');
  });

  test('what isn\'t right is never sent', () async {
    final chat = await thread();
    expect(await chat.send(const TextMessage('   ')), isA<SendInvalid>());
    expect(await chat.send(const TextMessage('a bad word')), isA<SendInvalid>());
    expect(await chat.send(TextMessage('x' * 4001)), isA<SendInvalid>());
    expect(chat.messages.value, isEmpty);
  });

  test('a message that comes shows alone, is marked read, and the sender sees it seen', () async {
    final chat = await thread();
    await settle();
    await remote.send(Message(id: ChatIds.next(), threadId: chat.id, from: you, at: DateTime.now(), content: const TextMessage('hi')), [me, you]);
    await settle();
    expect(chat.messages.value.map((m) => (m.content as TextMessage).text), ['hi']);
    final mine = (await remote.inbox(me, limit: 30)).value!.items.single;
    expect(mine.unread, 0);
    final theirs = (await remote.inbox(you, limit: 30)).value!.items.single;
    expect(theirs.seenSeq, 1);
  });

  test('the middleware may leave a message out', () async {
    final chat = await thread();
    await settle();
    await remote.send(Message(id: ChatIds.next(), threadId: chat.id, from: you, at: DateTime.now(), content: const TextMessage('hidden')), [me, you]);
    await settle();
    expect(chat.messages.value, isEmpty);
  });

  test('offline it waits, and goes when the connection is back', () async {
    final chat = await thread();
    remote.reachable = false;
    final queued = await chat.send(const TextMessage('later'));
    expect(queued, isA<SendQueued>());
    expect(chat.messages.value.single.status, MessageStatus.sending);
    remote.reachable = true;
    await Messaging.i.wake();
    await settle();
    expect(chat.messages.value.single.status, MessageStatus.sent);
    expect(chat.messages.value.single.seq, 1);
  });

  test('while another runner holds the outbox, a message waits for it', () async {
    final local = MemoryLocal();
    await local.lease(me, 'job', until: DateTime.now().add(const Duration(minutes: 1)));
    await Messaging.init(MessagingConfig(remote: remote, local: local));
    await Messaging.i.login(me);
    final chat = await thread();
    expect(await chat.send(const TextMessage('wait')), isA<SendQueued>());
    await local.release(me, 'job');
    await Messaging.i.wake();
    await settle();
    expect(chat.messages.value.single.status, MessageStatus.sent);
  });

  test('the files of a message go up, several at once', () async {
    await Messaging.init(MessagingConfig(remote: remote, limits: const ChatLimits(uploads: 3)));
    await Messaging.i.login(me);
    final chat = await thread();
    final photos = [for (var n = 0; n < 5; n++) ChatFile(local: '/photo$n.jpg', size: 10, type: 'image/jpeg')];
    final sent = await chat.send(ImageMessage(photos));
    expect(sent, isA<SendDone>());
    expect((sent as SendDone).message.content.files.every((f) => f.remote != null), isTrue);
  });

  test('the same message twice is kept once', () async {
    final chat = await thread();
    final m = Message(id: ChatIds.next(), threadId: chat.id, from: me, at: DateTime.now(), content: const TextMessage('once'));
    final first = await remote.send(m, [me, you]);
    final again = await remote.send(m, [me, you]);
    expect(again.value!.seq, first.value!.seq);
    expect((await remote.since(chat.id, 0, limit: 100)).value!.items, hasLength(1));
  });

  test('a block ends the thread, which stays in the inbox, and blocks come a page at a time', () async {
    final chat = await thread();
    await settle();
    expect(Messaging.i.inbox.chats.value, hasLength(1));
    expect((await Messaging.i.block(you)).ok, isTrue);
    await settle();
    // Kept, as messengers keep it (the app says "You blocked them" on its row); nothing more can be sent in it.
    expect(Messaging.i.inbox.chats.value, hasLength(1));
    expect(await chat.send(const TextMessage('no')), isA<SendInvalid>());
    for (var n = 0; n < 35; n++) {
      await blocks.block(me, '${2000 + n}');
    }
    final first = (await Messaging.i.blocks()).value!;
    expect(first.items, hasLength(30));
    final second = (await Messaging.i.blocks(after: first.next)).value!;
    expect(second.items, hasLength(6));
    expect(second.last, isTrue);
  });

  test('a group: its members a page at a time; its owner leaving ends it', () async {
    final chat = (await Messaging.i.start(const Group([you, them], title: 'Trip'))).value!;
    expect(chat.info.value.kind, ChatKind.group);
    expect(chat.info.value.owner, me);
    final members = (await chat.members()).value!;
    expect(members.items.map((m) => m.id), containsAll([me, you, them]));
    expect((await chat.leave()).ok, isTrue);
    expect((await remote.thread(chat.id)).value!.closed, isTrue);
  });

  test('a member who isn\'t its owner leaves a group, which goes on', () async {
    final made = (await remote.group(you, [me, them])).value!;
    await settle();
    final chat = (await Messaging.i.activate(made.id)).value!;
    expect((await chat.leave()).ok, isTrue);
    final after = (await remote.thread(made.id)).value!;
    expect(after.closed, isFalse);
    expect(after.members, isNot(contains(me)));
  });

  test('taken out of a group, its row leaves the inbox', () async {
    final made = (await remote.group(you, [me, them])).value!;
    await settle();
    expect(Messaging.i.inbox.chats.value.map((r) => r.threadId), contains(made.id));
    await remote.remove(made.id, you, me);
    await settle();
    expect(Messaging.i.inbox.chats.value.map((r) => r.threadId), isNot(contains(made.id)));
  });

  test('search finds what this phone kept', () async {
    final chat = await thread();
    await chat.send(const TextMessage('Meet at the lake'));
    await settle();
    final found = await Messaging.i.search('LAKE');
    expect(found.value!.single.threadId, chat.id);
    expect((await Messaging.i.search('  ')).failure, ChatFailure.invalid);
  });

  test('create makes a thread without opening it; end closes one for everyone', () async {
    final made = (await Messaging.i.create(const Thread(you))).value!;
    expect(Messaging.i.stack.value, isEmpty);
    expect((await Messaging.i.end(made.id)).ok, isTrue);
    expect((await remote.thread(made.id)).value!.closed, isTrue);
  });

  test('the inbox is one across logins: what listens keeps hearing it', () async {
    final inbox = Messaging.i.inbox;
    await thread();
    await settle();
    expect(inbox.chats.value, hasLength(1));
    await Messaging.i.logout();
    expect(inbox.chats.value, isEmpty);
    await Messaging.i.login(me);
    await settle();
    expect(identical(Messaging.i.inbox, inbox), isTrue);
    expect(inbox.chats.value, hasLength(1));
  });

  test('reports: several at once, one result each', () async {
    final chat = await thread();
    final results = await Messaging.i.report([
      ChatReport(threadId: chat.id, reasons: const ['spam']),
      MessageReport(threadId: chat.id, messageId: ChatIds.next(), reasons: const ['abuse'], note: 'rude'),
      ChatReport(threadId: chat.id, reasons: const []),
    ]);
    expect(results.map((r) => r.ok), [true, true, false]);
    expect(reports.sent, hasLength(2));
  });

  test('every open stacks; closing shows the one under it', () async {
    final a = await thread();
    final b = (await Messaging.i.start(const Thread(them))).value!;
    expect(Messaging.i.top, b);
    expect(Messaging.i.stack.value, [a, b]);
    await Messaging.i.activate(a.id);
    expect(Messaging.i.top, a);
    Messaging.i.deactivate(a);
    expect(Messaging.i.top, b);
  });

  test('the inbox: pinned first, muted not counted, a hidden row back with its next message', () async {
    final a = await thread();
    final b = (await Messaging.i.start(const Thread(them))).value!;
    Messaging.i.deactivate(a);
    Messaging.i.deactivate(b);
    final inbox = Messaging.i.inbox;
    await inbox.pin(a.id);
    await settle();
    expect(inbox.chats.value.first.threadId, a.id);
    await remote.send(Message(id: ChatIds.next(), threadId: b.id, from: them, at: DateTime.now(), content: const TextMessage('1')), [me, them]);
    await settle();
    expect(inbox.unread.value, 1);
    await inbox.mute(b.id);
    expect(inbox.unread.value, 0);
    await inbox.hide(b.id);
    expect(inbox.chats.value.map((r) => r.threadId), [a.id]);
    await remote.send(Message(id: ChatIds.next(), threadId: b.id, from: them, at: DateTime.now(), content: const TextMessage('2')), [me, them]);
    await settle();
    expect(inbox.chats.value.map((r) => r.threadId), contains(b.id));
  });

  test('signed out, every call says so', () async {
    await Messaging.i.logout();
    expect((await Messaging.i.activate(ChatIds.next())).failure, ChatFailure.signedOut);
    expect((await Messaging.i.start(const Thread(you))).failure, ChatFailure.signedOut);
    expect((await Messaging.i.block(you)).failure, ChatFailure.signedOut);
  });

  test('a second login for the same user waits for the first: the outbox is loaded by then', () async {
    final remote = MemoryRemote();
    final local = MemoryLocal();
    final thread = (await remote.pair('1001', '1002')).value!;
    await local.saveOutbox('1001', [
      OutboxItem(
        message: Message(id: ChatIds.next(), threadId: thread.id, from: '1001', at: DateTime.now(), content: const TextMessage('waiting')),
        members: thread.members,
      ),
    ]);
    remote.reachable = false;
    await Messaging.init(MessagingConfig(remote: remote, local: local));
    final first = Messaging.i.login('1001');
    await Messaging.i.login('1001');
    expect(Messaging.i.waiting.value, hasLength(1));
    await first;
    remote.reachable = true;
  });
}
