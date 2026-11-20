import 'dart:async';

import 'package:flutter_chat/flutter_chat.dart';
import 'contract_runner.dart';

/// Three people and the server as each of them sees it: [remoteOf] gives a user's own [ChatRemote] (signed in as
/// them on a real server, as two phones would be; the in-memory server gives the same one to all).
class ChatContract {
  /// Three [users], each with their own remote.
  const ChatContract({required this.users, required this.remoteOf});

  /// Three new people.
  final List<String> users;
  /// A user's own remote, signed in as them.
  final ChatRemote Function(String user) remoteOf;
}

/// Every case of [ChatRemote]'s contract, against what [make] gives for each test (three new people each time, so
/// nothing one test made shows in another).
void testChatRemote(String name, FutureOr<ChatContract> Function() make, {required ContractRunner runner, Duration settle = const Duration(milliseconds: 300)}) {
  final ContractRunner(:group, :test, :setUp, :expect) = runner;
  late String a, b, c;
  late ChatRemote Function(String user) r;
  Future<void> wait() => Future<void>.delayed(settle);

  Message text(String threadId, String from, String words, {String? id}) =>
      Message(id: id ?? ChatIds.next(), threadId: threadId, from: from, at: DateTime.now(), content: TextMessage(words));

  Future<ChatThread> pair() async => (await r(a).pair(a, b)).value!;

  group('$name keeps the ChatRemote contract', () {
    setUp(() async {
      final contract = await make();
      [a, b, c] = contract.users;
      r = contract.remoteOf;
    });

    test('a pair has one thread, whoever asks, with a row for each', () async {
      final first = await pair();
      final again = (await r(b).pair(b, a)).value!;
      expect(again.id, first.id);
      expect(ChatIds.valid(first.id), true);
      expect(first.kind, ChatKind.thread);
      expect(first.members, [a, b]..sort());
      final row = (await r(b).inbox(b, limit: 30)).value!.items.single;
      expect(row.threadId, first.id);
      expect(row.partner, a);
    });

    test('nobody makes a thread with themselves', () async {
      expect((await r(a).pair(a, a)).ok, false);
    });

    test('a thread not there is notFound', () async {
      expect((await r(a).thread(ChatIds.next())).failure, ChatFailure.notFound);
    });

    test('a group: its maker owns it, everyone has a row', () async {
      final g = (await r(a).group(a, [b, c], title: 'Team')).value!;
      expect(g.kind, ChatKind.group);
      expect(g.owner, a);
      expect(g.members.toSet().containsAll([a, b, c]), true);
      final members = (await r(a).members(g.id, limit: 30)).value!.items;
      expect(members.firstWhere((m) => m.id == a).role, MemberRole.owner);
      expect((await r(c).inbox(c, limit: 30)).value!.items.single.title, 'Team');
    });

    test('messages get seq 1, 2, 3…; the same id twice is kept once', () async {
      final t = await pair();
      final one = text(t.id, a, 'one');
      expect((await r(a).send(one, t.members)).value!.seq, 1);
      expect((await r(b).send(text(t.id, b, 'two'), t.members)).value!.seq, 2);
      expect((await r(a).send(one, t.members)).value!.seq, 1);
      expect((await r(a).since(t.id, 0, limit: 100)).value!.items.map((m) => m.seq), [1, 2]);
    });

    test('the same message sent twice at once is kept once (a retry while the first is on its way)', () async {
      final t = await pair();
      final one = text(t.id, a, 'once');
      final both = await Future.wait([r(a).send(one, t.members), r(a).send(one, t.members)]);
      final seqs = {for (final sent in both) if (sent.ok) sent.value!.seq};
      expect(seqs.length <= 1, true);
      expect((await r(a).since(t.id, 0, limit: 100)).value!.items.length, 1);
    });

    test('a send tells every row: last message, and one more unread for the others', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'hello'), t.members);
      final mine = (await r(a).inbox(a, limit: 30)).value!.items.single;
      final theirs = (await r(b).inbox(b, limit: 30)).value!.items.single;
      expect(theirs.seq, 1);
      expect(theirs.from, a);
      expect(theirs.preview, 'hello');
      expect(theirs.unread, 1);
      expect(mine.unread, 0);
    });

    test('only a member writes, and nobody in a closed thread', () async {
      final t = await pair();
      expect((await r(c).send(text(t.id, c, 'hi'), t.members)).ok, false);
      expect((await r(a).close(t.id, a)).ok, true);
      expect((await r(a).thread(t.id)).value!.closed, true);
      expect((await r(b).inbox(b, limit: 30)).value!.items.single.closed, true);
      expect((await r(b).send(text(t.id, b, 'late'), t.members)).failure, ChatFailure.closed);
    });

    test('since and before give pages in order, and say when more are left', () async {
      final t = await pair();
      for (var n = 0; n < 25; n++) {
        await r(a).send(text(t.id, a, '$n'), t.members);
      }
      final first = (await r(b).since(t.id, 0, limit: 10)).value!;
      expect(first.items.map((m) => m.seq), List.generate(10, (n) => n + 1));
      expect(first.last, false);
      final end = (await r(b).since(t.id, 20, limit: 10)).value!;
      expect(end.items.map((m) => m.seq), [21, 22, 23, 24, 25]);
      expect(end.last, true);
      final older = (await r(b).before(t.id, 21, limit: 10)).value!;
      expect(older.items.map((m) => m.seq), List.generate(10, (n) => n + 11));
      expect(older.last, false);
      expect((await r(b).before(t.id, 11, limit: 10)).value!.last, true);
    });

    test('watch gives each new message alone, after the seq asked', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'old'), t.members);
      final heard = <int>[];
      final sub = r(b).watch(t.id, after: 1).listen((m) => heard.add(m.seq));
      await wait();
      await r(a).send(text(t.id, a, 'new'), t.members);
      await r(b).send(text(t.id, b, 'newer'), t.members);
      await wait();
      await sub.cancel();
      expect(heard, [2, 3]);
    });

    test('read empties the reader\'s unread; with receipts the sender sees it seen', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'see me'), t.members);
      expect((await r(b).read(b, t.id, 1, receipts: true)).ok, true);
      expect((await r(b).inbox(b, limit: 30)).value!.items.single.unread, 0);
      expect((await r(a).inbox(a, limit: 30)).value!.items.single.seenSeq, 1);
    });

    test('read without receipts tells the sender nothing', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'quiet'), t.members);
      await r(b).read(b, t.id, 1, receipts: false);
      expect((await r(a).inbox(a, limit: 30)).value!.items.single.seenSeq, 0);
    });

    test('the inbox: newest first, a page at a time, and watched as it changes', () async {
      final ab = await pair();
      final ac = (await r(a).pair(a, c)).value!;
      await r(a).send(text(ab.id, a, 'later'), ab.members);
      final page = (await r(a).inbox(a, limit: 1)).value!;
      expect(page.items.single.threadId, ab.id);
      final next = (await r(a).inbox(a, after: page.next, limit: 1)).value!;
      expect(next.items.single.threadId, ac.id);
      final seen = <int>[];
      final sub = r(a).watchInbox(a, limit: 30).listen((rows) => seen.add(rows.length));
      await wait();
      await r(c).send(text(ac.id, c, 'ping'), ac.members);
      await wait();
      await sub.cancel();
      expect(seen.first, 2);
      expect(seen.length > 1, true);
    });

    test('a group\'s owner adds and removes; a member only removes themselves', () async {
      final g = (await r(a).group(a, [b])).value!;
      expect((await r(b).add(g.id, b, [c])).ok, false);
      expect((await r(a).add(g.id, a, [c])).ok, true);
      expect((await r(c).inbox(c, limit: 30)).value!.items.single.threadId, g.id);
      expect((await r(b).remove(g.id, b, c)).ok, false);
      expect((await r(b).remove(g.id, b, b)).ok, true);
      expect((await r(a).thread(g.id)).value!.members.contains(b), false);
    });

    test('members come a page at a time', () async {
      final g = (await r(a).group(a, [b, c])).value!;
      final first = (await r(a).members(g.id, limit: 2)).value!;
      expect(first.items.length, 2);
      final rest = (await r(a).members(g.id, after: first.next, limit: 2)).value!;
      expect(rest.items.length, 1);
      expect(rest.last, true);
    });

    test('an event (an edit, an unsend, a reaction) moves only the rows\' seq', () async {
      final t = await pair();
      final hello = text(t.id, a, 'hello');
      await r(a).send(hello, t.members);
      final event = Message(id: ChatIds.next(), threadId: t.id, from: b, at: DateTime.now(), content: ReactionMessage(hello.id, '❤️'));
      expect((await r(b).send(event, t.members)).value!.seq, 2);
      final theirs = (await r(b).inbox(b, limit: 30)).value!.items.single;
      final mine = (await r(a).inbox(a, limit: 30)).value!.items.single;
      expect(mine.seq, 2);
      expect(mine.preview, 'hello');
      expect(mine.from, a);
      expect(mine.unread, 0);
      expect(theirs.unread, 1);
      expect((await r(a).since(t.id, 1, limit: 10)).value!.items.single.content is ReactionMessage, true);
    });

    test('receipts: each member\'s delivered and seen, never going back', () async {
      final t = await pair();
      for (var n = 0; n < 3; n++) {
        await r(a).send(text(t.id, a, '$n'), t.members);
      }
      final heard = <Map<String, ChatReceipt>>[];
      final sub = r(a).watchReceipts(t.id).listen(heard.add);
      await r(b).deliver(b, t.id, 3);
      await r(b).read(b, t.id, 2, receipts: true);
      await r(b).deliver(b, t.id, 1);
      await wait();
      await sub.cancel();
      expect(heard.last[b]!.delivered, 3);
      expect(heard.last[b]!.seen, 2);
      expect((await r(c).deliver(c, t.id, 3)).ok, false);
    });

    test('typing: the others see who types, until they stop', () async {
      final t = await pair();
      final heard = <Set<String>>[];
      final sub = r(b).watchTyping(t.id).listen(heard.add);
      await wait();
      await r(a).typing(a, t.id, on: true);
      await wait();
      expect(heard.last.contains(a), true);
      await r(a).typing(a, t.id, on: false);
      await wait();
      await sub.cancel();
      expect(heard.last.contains(a), false);
    });

    test('presence: online, then gone with when', () async {
      final heard = <Map<String, ChatPresence>>[];
      final sub = r(b).watchPresence([a]).listen(heard.add);
      await wait();
      await r(a).presence(a, online: true);
      await wait();
      expect(heard.last[a]!.online, true);
      await r(a).presence(a, online: false);
      await wait();
      await sub.cancel();
      expect(heard.last[a]!.online, false);
      expect(heard.last[a]!.lastSeen != null, true);
    });

    test('a device gets pushes at its token, and stops', () async {
      expect((await r(a).device(a, 'phone-1', 'token-1')).ok, true);
      expect((await r(a).device(a, 'phone-1', 'token-2')).ok, true);
      expect((await r(a).device(a, 'phone-1', null)).ok, true);
    });

    test('a forward\'s mark and a disappearing message\'s time come back as sent', () async {
      final t = await pair();
      final expires = DateTime.fromMillisecondsSinceEpoch(DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch);
      final m = Message(id: ChatIds.next(), threadId: t.id, from: a, at: DateTime.now(), content: const TextMessage('soon gone'), forwarded: true, expiresAt: expires);
      expect((await r(a).send(m, t.members)).ok, true);
      final back = (await r(b).since(t.id, 0, limit: 10)).value!.items.single;
      expect(back.forwarded, true);
      expect(back.expiresAt, expires);
    });

    test('search finds the members\' words, newest first, nobody else\'s (or is unsupported)', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'Hello there'), t.members);
      await r(b).send(text(t.id, b, 'hello back'), t.members);
      await r(a).send(text(t.id, a, 'bye'), t.members);
      final found = await r(a).search(a, 'HELLO', limit: 10);
      if (found.failure == ChatFailure.unsupported) return;
      expect([for (final m in found.value!) (m.content as TextMessage).text], ['hello back', 'Hello there']);
      expect((await r(a).search(a, 'hello', threadId: t.id, limit: 1)).value!.length, 1);
      expect((await r(c).search(c, 'hello', limit: 10)).value!.isEmpty, true);
    });

    test('search finds what the chat shows: an edit\'s new words, nothing unsent (or is unsupported)', () async {
      final t = await pair();
      final first = text(t.id, a, 'secret plan'), second = text(t.id, a, 'old words');
      await r(a).send(first, t.members);
      await r(a).send(second, t.members);
      Message event(MessageContent content) => Message(id: ChatIds.next(), threadId: t.id, from: a, at: DateTime.now(), content: content);
      await r(a).send(event(UnsendMessage(first.id)), t.members);
      await r(a).send(event(EditMessage(second.id, const TextMessage('new words'))), t.members);
      final secret = await r(a).search(a, 'secret', limit: 10);
      if (secret.failure == ChatFailure.unsupported) return;
      expect(secret.value!.isEmpty, true);
      expect((await r(a).search(a, 'old', limit: 10)).value!.isEmpty, true);
      expect((await r(a).search(a, 'new', limit: 10)).value!.single.id, second.id);
    });

    test('a disappearing message\'s words never wait in a row', () async {
      final t = await pair();
      final m = Message(id: ChatIds.next(), threadId: t.id, from: a, at: DateTime.now(), content: const TextMessage('gone soon'), expiresAt: DateTime.now().add(const Duration(minutes: 1)));
      await r(a).send(m, t.members);
      expect((await r(b).inbox(b, limit: 30)).value!.items.single.preview.isEmpty, true);
    });

    test('wipe takes a user\'s threads away', () async {
      final t = await pair();
      await r(a).send(text(t.id, a, 'bye'), t.members);
      expect((await r(a).wipe(a)).ok, true);
      expect((await r(a).inbox(a, limit: 30)).value!.items.isEmpty, true);
      expect((await r(b).inbox(b, limit: 30)).value!.items.isEmpty, true);
    });
  });
}
