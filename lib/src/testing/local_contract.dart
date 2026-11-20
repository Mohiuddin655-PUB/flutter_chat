import 'dart:async';

import 'contract_runner.dart';

import '../delegates/chat_local.dart';
import '../ids.dart';
import '../limits.dart';
import '../models/chat_file.dart';
import '../models/chat_thread.dart';
import '../models/inbox_entry.dart';
import '../models/inbox_marks.dart';
import '../models/message.dart';
import '../models/message_content.dart';
import '../models/outbox_item.dart';

/// Every case of [ChatLocal]'s contract, against the store [make] gives (an empty one) for each test. [reopen], when
/// given, gives the same store opened again (as after the app restarts), to prove it lasts.
void testChatLocal(String name, FutureOr<ChatLocal> Function() make, {required ContractRunner runner, FutureOr<ChatLocal> Function(ChatLocal store)? reopen}) {
  final ContractRunner(:group, :test, :setUp, :expect) = runner;
  const me = '7101', you = '7102';
  final threadId = ChatIds.next();
  late ChatLocal local;

  Message message(int seq, {MessageContent content = const TextMessage('hi'), MessageStatus status = MessageStatus.sent}) =>
      Message(id: ChatIds.next(), threadId: threadId, from: me, at: DateTime.fromMillisecondsSinceEpoch(1000 + seq), content: content, seq: seq, status: status);

  Future<ChatLocal> again() async => reopen == null ? local : await reopen(local);

  group('$name keeps the ChatLocal contract', () {
    setUp(() async => local = await make());

    test('inbox rows are kept and read back', () async {
      final row = InboxEntry(threadId: threadId, kind: ChatKind.thread, at: DateTime.fromMillisecondsSinceEpoch(5000), partner: you, seq: 3, unread: 2, preview: 'yo');
      await local.saveInbox(me, [row]);
      final back = (await (await again()).inbox(me)).single;
      expect(back.threadId, threadId);
      expect(back.partner, you);
      expect(back.unread, 2);
      expect(back.preview, 'yo');
      expect((await local.inbox(you)).isEmpty, true);
    });

    test('messages: one per id, oldest first, the newest page, older ones before a seq', () async {
      final all = [for (var n = 1; n <= 30; n++) message(n)];
      await local.saveMessages(me, threadId, all);
      await local.saveMessages(me, threadId, [all[0].copyWith(content: const TextMessage('changed'))]);
      final store = await again();
      final newest = await store.messages(me, threadId, limit: 10);
      expect(newest.map((m) => m.seq), List.generate(10, (n) => n + 21));
      final older = await store.messages(me, threadId, before: 11, limit: 5);
      expect(older.map((m) => m.seq), [6, 7, 8, 9, 10]);
      final first = await store.messages(me, threadId, before: 2, limit: 5);
      expect((first.single.content as TextMessage).text, 'changed');
    });

    test('a long history comes a page at a time, in order', () async {
      await local.saveMessages(me, threadId, [for (var n = 1; n <= 1000; n++) message(n)]);
      var before = 1001, read = 0;
      while (true) {
        final page = await local.messages(me, threadId, before: before, limit: 100);
        if (page.isEmpty) break;
        expect(page.map((m) => m.seq), List.generate(page.length, (n) => before - page.length + n));
        before = page.first.seq;
        read += page.length;
      }
      expect(read, 1000);
    });

    test('messages removed, and a whole chat forgotten, leave the rest', () async {
      final other = ChatIds.next();
      final kept = [message(1), message(2), message(3)];
      await local.saveMessages(me, threadId, kept);
      await local.saveMessages(me, other, [Message(id: ChatIds.next(), threadId: other, from: me, at: DateTime.now(), content: const TextMessage('x'), seq: 1)]);
      await local.saveSynced(me, threadId, 3);
      await local.removeMessages(me, threadId, [kept[1].id]);
      expect((await local.messages(me, threadId, limit: 10)).map((m) => m.seq), [1, 3]);
      await local.forget(me, threadId);
      expect((await local.messages(me, threadId, limit: 10)).isEmpty, true);
      expect(await local.synced(me, threadId), 0);
      expect((await local.messages(me, other, limit: 10)).length, 1);
    });

    test('search: words in any case, newest first, as many as asked, one chat or all', () async {
      final other = ChatIds.next();
      await local.saveMessages(me, threadId, [
        message(1, content: const TextMessage('Hello there')),
        message(2, content: const TextMessage('nothing')),
        message(3, content: const LinkMessage('https://hello.example')),
      ]);
      await local.saveMessages(me, other, [Message(id: ChatIds.next(), threadId: other, from: me, at: DateTime.fromMillisecondsSinceEpoch(9999), content: const TextMessage('hello again'), seq: 1)]);
      final all = await local.search(me, 'HELLO', limit: 10);
      expect(all.map((m) => m.threadId), [other, threadId, threadId]);
      expect((await local.search(me, 'hello', threadId: threadId, limit: 1)).length, 1);
      expect((await local.search(you, 'hello', limit: 10)).isEmpty, true);
    });

    test('how far each chat is in step with the server', () async {
      expect(await local.synced(me, threadId), 0);
      await local.saveSynced(me, threadId, 42);
      expect(await (await again()).synced(me, threadId), 42);
    });

    test('the outbox keeps its messages, their files on the phone, and what failed', () async {
      final m = message(0, content: const ImageMessage([ChatFile(local: '/photo.jpg', size: 9, type: 'image/jpeg')]), status: MessageStatus.sending);
      await local.saveOutbox(me, [OutboxItem(message: m, members: [me, you], up: const {0}, tries: 2)]);
      final back = (await (await again()).outbox(me)).single;
      expect(back.id, m.id);
      expect(back.members, [me, you]);
      expect(back.up, {0});
      expect(back.tries, 2);
      expect(back.message.content.files.single.local, '/photo.jpg');
      // As the package keeps it, it is parsed back with the package's own checks.
      expect(OutboxItem.parse(back.toJson(), const ChatLimits()) != null, true);
    });

    test('marks: pinned, muted, flagged, hidden', () async {
      final until = DateTime.fromMillisecondsSinceEpoch(9000);
      await local.saveMarks(me, InboxMarks(pinned: {threadId}, muted: {threadId: until}, flagged: {threadId}, hidden: {'x'}));
      final back = await (await again()).marks(me);
      expect(back.pinned, {threadId});
      expect(back.muted[threadId], until);
      expect(back.flagged, {threadId});
      expect(back.hidden, {'x'});
    });

    test('the lease: one runner at a time, until it lets go or its time ends', () async {
      final soon = DateTime.now().add(const Duration(minutes: 1));
      expect(await local.lease(me, 'app', until: soon), true);
      expect(await local.lease(me, 'job', until: soon), false);
      expect(await local.lease(me, 'app', until: soon), true);
      await local.release(me, 'app');
      expect(await local.lease(me, 'job', until: DateTime.now().subtract(const Duration(seconds: 1))), true);
      expect(await local.lease(me, 'app', until: soon), true);
    });

    test('a file to send is kept until it is dropped', () async {
      final kept = await local.keepFile(me, '/picked/photo.jpg');
      expect(kept.isNotEmpty, true);
      await local.dropFile(me, kept);
    });

    test('clear takes everything of one account away', () async {
      await local.saveInbox(me, [InboxEntry(threadId: threadId, kind: ChatKind.thread, at: DateTime.now(), partner: you)]);
      await local.saveSynced(me, threadId, 3);
      await local.saveInbox(you, [InboxEntry(threadId: threadId, kind: ChatKind.thread, at: DateTime.now(), partner: me)]);
      await local.clear(me);
      expect((await local.inbox(me)).isEmpty, true);
      expect(await local.synced(me, threadId), 0);
      expect((await local.inbox(you)).length, 1);
    });
  });
}
