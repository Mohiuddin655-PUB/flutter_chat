import 'dart:async';

import '../delegates/chat_remote.dart';
import '../ids.dart';
import '../models/chat_failure.dart';
import '../models/chat_live.dart';
import '../models/chat_member.dart';
import '../models/chat_page.dart';
import '../models/chat_result.dart';
import '../models/chat_thread.dart';
import '../models/inbox_entry.dart';
import '../models/message.dart';
import 'memory_live.dart';

/// A whole server in memory: the default [ChatRemote], and the one the package's tests run against. Set [reachable]
/// to false to act offline.
class MemoryRemote implements ChatRemote {
  MemoryRemote({this.previewLength = 80});

  /// Characters of a message kept in its rows.
  final int previewLength;

  bool reachable = true;

  final _threads = <String, ChatThread>{};
  final _pairs = <String, String>{};
  final _members = <String, Map<String, ChatMember>>{};
  final _messages = <String, List<Message>>{};
  final _rows = <String, Map<String, InboxEntry>>{};
  final _inboxes = <String, StreamController<void>>{};
  final _feeds = <String, StreamController<Message>>{};
  final _live = MemoryLive();

  /// Each user's devices and their push tokens (for tests to look at).
  final devices = <String, Map<String, String>>{};

  ChatResult<T>? _offline<T>() => reachable ? null : const ChatFailed(ChatFailure.unreachable);

  List<InboxEntry> _sorted(String uid) {
    final rows = [...?_rows[uid]?.values]..sort((a, b) => b.at.compareTo(a.at));
    return rows;
  }

  ChatPage<T> _slice<T>(List<T> all, String? after, int limit) {
    final start = int.tryParse(after ?? '') ?? 0;
    final end = (start + limit).clamp(0, all.length);
    return ChatPage(all.sublist(start.clamp(0, all.length), end), next: end < all.length ? '$end' : null);
  }

  void _told(String uid) => _inboxes[uid]?.add(null);

  @override
  Future<ChatResult<ChatPage<InboxEntry>>> inbox(String uid, {String? after, required int limit}) async =>
      _offline() ?? ChatOk(_slice(_sorted(uid), after, limit));

  @override
  Stream<List<InboxEntry>> watchInbox(String uid, {required int limit}) {
    final changes = _inboxes.putIfAbsent(uid, StreamController<void>.broadcast).stream;
    StreamSubscription<void>? sub;
    late final StreamController<List<InboxEntry>> out;
    // Changes are heard from the moment it is listened to, so none is missed between the first rows and the next.
    out = StreamController<List<InboxEntry>>(
      onListen: () {
        sub = changes.listen((_) => out.add(_sorted(uid).take(limit).toList()));
        out.add(_sorted(uid).take(limit).toList());
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<ChatResult<ChatThread>> thread(String id) async {
    final thread = _threads[id];
    return _offline() ?? (thread == null ? const ChatFailed(ChatFailure.notFound) : ChatOk(thread));
  }

  ChatThread _make(ChatKind kind, String owner, List<String> members, String title) {
    final now = DateTime.now();
    final ids = {...members, owner}.toList()..sort();
    final thread = ChatThread(id: ChatIds.next(), kind: kind, members: ids, at: now, owner: kind == ChatKind.group ? owner : null, title: title);
    _threads[thread.id] = thread;
    _members[thread.id] = {
      for (final id in [owner, ...ids.where((i) => i != owner)])
        id: ChatMember(id: id, role: kind == ChatKind.group && id == owner ? MemberRole.owner : MemberRole.member, joinedAt: now),
    };
    _messages[thread.id] = [];
    for (final id in ids) {
      _row(id, thread, at: now);
    }
    return thread;
  }

  void _row(String uid, ChatThread thread, {required DateTime at}) {
    (_rows[uid] ??= {})[thread.id] = InboxEntry(
      threadId: thread.id,
      kind: thread.kind,
      at: at,
      partner: thread.partnerOf(uid),
      title: thread.title,
      seq: thread.seq,
      closed: thread.closed,
    );
    _told(uid);
  }

  @override
  Future<ChatResult<ChatThread>> pair(String me, String other) async {
    if (_offline<ChatThread>() case final failed?) return failed;
    if (me == other || !ChatIds.valid(me) || !ChatIds.valid(other)) return const ChatFailed(ChatFailure.invalid);
    final key = ChatIds.pair(me, other);
    final found = _threads[_pairs[key]];
    if (found != null) return ChatOk(found);
    final thread = _make(ChatKind.thread, me, [me, other], '');
    _pairs[key] = thread.id;
    return ChatOk(thread);
  }

  @override
  Future<ChatResult<ChatThread>> group(String owner, List<String> members, {String title = ''}) async {
    if (_offline<ChatThread>() case final failed?) return failed;
    if (members.any((m) => !ChatIds.valid(m)) || !ChatIds.valid(owner)) return const ChatFailed(ChatFailure.invalid);
    return ChatOk(_make(ChatKind.group, owner, members, title));
  }

  @override
  Future<ChatResult<ChatPage<ChatMember>>> members(String threadId, {String? after, required int limit}) async {
    if (_offline<ChatPage<ChatMember>>() case final failed?) return failed;
    final members = _members[threadId];
    return members == null ? const ChatFailed(ChatFailure.notFound) : ChatOk(_slice([...members.values], after, limit));
  }

  bool _manages(String threadId, String by) {
    final role = _members[threadId]?[by]?.role;
    return role == MemberRole.owner || role == MemberRole.admin;
  }

  @override
  Future<ChatResult<void>> add(String threadId, String by, List<String> ids) async {
    if (_offline<void>() case final failed?) return failed;
    final thread = _threads[threadId];
    if (thread == null) return const ChatFailed(ChatFailure.notFound);
    if (thread.kind != ChatKind.group || !_manages(threadId, by)) return const ChatFailed(ChatFailure.refused);
    if (thread.closed) return const ChatFailed(ChatFailure.closed);
    final now = DateTime.now();
    for (final id in ids.where((id) => !thread.members.contains(id))) {
      _members[threadId]![id] = ChatMember(id: id, role: MemberRole.member, joinedAt: now);
    }
    final updated = thread.copyWith(members: [..._members[threadId]!.keys]..sort());
    _threads[threadId] = updated;
    for (final id in ids) {
      _row(id, updated, at: now);
    }
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> remove(String threadId, String by, String id) async {
    if (_offline<void>() case final failed?) return failed;
    final thread = _threads[threadId];
    if (thread == null || !thread.members.contains(id)) return const ChatFailed(ChatFailure.notFound);
    if (thread.kind != ChatKind.group || (by != id && !_manages(threadId, by))) return const ChatFailed(ChatFailure.refused);
    _members[threadId]!.remove(id);
    _threads[threadId] = thread.copyWith(members: [..._members[threadId]!.keys]..sort());
    _rows[id]?.remove(threadId);
    _told(id);
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<ChatPage<Message>>> since(String threadId, int seq, {required int limit}) async {
    if (_offline<ChatPage<Message>>() case final failed?) return failed;
    final all = _messages[threadId];
    if (all == null) return const ChatFailed(ChatFailure.notFound);
    final after = all.where((m) => m.seq > seq).toList();
    final items = after.take(limit).toList();
    return ChatOk(ChatPage(items, next: after.length > limit ? '${items.last.seq}' : null));
  }

  @override
  Future<ChatResult<ChatPage<Message>>> before(String threadId, int seq, {required int limit}) async {
    if (_offline<ChatPage<Message>>() case final failed?) return failed;
    final all = _messages[threadId];
    if (all == null) return const ChatFailed(ChatFailure.notFound);
    final earlier = all.where((m) => m.seq < seq).toList();
    final items = earlier.length > limit ? earlier.sublist(earlier.length - limit) : earlier;
    return ChatOk(ChatPage(items, next: earlier.length > limit ? '${items.first.seq}' : null));
  }

  @override
  Stream<Message> watch(String threadId, {required int after}) =>
      _feeds.putIfAbsent(threadId, StreamController<Message>.broadcast).stream.where((m) => m.seq > after);

  @override
  Future<ChatResult<Message>> send(Message message, List<String> members) async {
    if (_offline<Message>() case final failed?) return failed;
    final thread = _threads[message.threadId];
    if (thread == null) return const ChatFailed(ChatFailure.notFound);
    if (!thread.members.contains(message.from)) return const ChatFailed(ChatFailure.refused);
    final all = _messages[thread.id]!;
    for (final kept in all) {
      if (kept.id == message.id) return ChatOk(kept);
    }
    if (thread.closed) return const ChatFailed(ChatFailure.closed);
    final seq = thread.seq + 1;
    final now = DateTime.now();
    final kept = message.copyWith(seq: seq, status: MessageStatus.sent);
    all.add(kept);
    final updated = thread.copyWith(seq: seq);
    _threads[thread.id] = updated;
    final preview = kept.content.preview;
    for (final id in updated.members) {
      final row = _rows[id]?[thread.id];
      if (kept.content.silent && row != null) {
        // An event moves only the row's seq.
        (_rows[id] ??= {})[thread.id] = InboxEntry.parse(id, thread.id, {...row.toJson(), 'seq': seq}, previewLength: previewLength)!;
        _told(id);
        continue;
      }
      (_rows[id] ??= {})[thread.id] = InboxEntry(
        threadId: thread.id,
        kind: thread.kind,
        at: now,
        partner: updated.partnerOf(id),
        title: thread.title,
        seq: seq,
        readSeq: id == kept.from ? seq : row?.readSeq ?? 0,
        seenSeq: row?.seenSeq ?? 0,
        from: kept.from,
        preview: preview.length > previewLength ? preview.substring(0, previewLength) : preview,
        unread: id == kept.from ? 0 : (row?.unread ?? 0) + 1,
        closed: updated.closed,
      );
      _told(id);
    }
    _feeds[thread.id]?.add(kept);
    return ChatOk(kept);
  }

  @override
  Future<ChatResult<void>> read(String uid, String threadId, int seq, {required bool receipts}) async {
    if (_offline<void>() case final failed?) return failed;
    final thread = _threads[threadId], row = _rows[uid]?[threadId];
    if (thread == null || row == null) return const ChatFailed(ChatFailure.notFound);
    _rows[uid]![threadId] = row.copyWith(unread: 0, readSeq: seq > row.readSeq ? seq : row.readSeq);
    _told(uid);
    _live.receipt(threadId, uid, seen: seq);
    if (receipts) {
      for (final id in thread.members.where((m) => m != uid)) {
        final theirs = _rows[id]?[threadId];
        if (theirs == null || theirs.seenSeq >= seq) continue;
        _rows[id]![threadId] = theirs.copyWith(seenSeq: seq);
        _told(id);
      }
    }
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> deliver(String uid, String threadId, int seq) async {
    if (_offline<void>() case final failed?) return failed;
    if (!(_threads[threadId]?.members.contains(uid) ?? false)) return const ChatFailed(ChatFailure.refused);
    _live.receipt(threadId, uid, delivered: seq);
    return const ChatOk(null);
  }

  @override
  Stream<Map<String, ChatReceipt>> watchReceipts(String threadId) => _live.watch(() => _live.receiptsOf(threadId));

  @override
  Future<ChatResult<void>> typing(String uid, String threadId, {required bool on}) async {
    if (_offline<void>() case final failed?) return failed;
    if (!(_threads[threadId]?.members.contains(uid) ?? false)) return const ChatFailed(ChatFailure.refused);
    _live.typing(threadId, uid, on);
    return const ChatOk(null);
  }

  @override
  Stream<Set<String>> watchTyping(String threadId) => _live.watch(() => _live.typingIn(threadId));

  @override
  Future<ChatResult<void>> presence(String uid, {required bool online}) async {
    if (_offline<void>() case final failed?) return failed;
    _live.presence(uid, online);
    return const ChatOk(null);
  }

  @override
  Stream<Map<String, ChatPresence>> watchPresence(List<String> ids) => _live.watch(() => _live.presenceOf(ids));

  @override
  Future<ChatResult<void>> device(String uid, String deviceId, String? token) async {
    if (_offline<void>() case final failed?) return failed;
    if (!ChatIds.valid(uid) || deviceId.isEmpty) return const ChatFailed(ChatFailure.invalid);
    token == null ? devices[uid]?.remove(deviceId) : (devices[uid] ??= {})[deviceId] = token;
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> close(String threadId, String by) async {
    if (_offline<void>() case final failed?) return failed;
    final thread = _threads[threadId];
    if (thread == null) return const ChatFailed(ChatFailure.notFound);
    if (!thread.members.contains(by)) return const ChatFailed(ChatFailure.refused);
    _threads[threadId] = thread.copyWith(closed: true);
    for (final id in thread.members) {
      final row = _rows[id]?[threadId];
      if (row == null) continue;
      _rows[id]![threadId] = row.copyWith(closed: true);
      _told(id);
    }
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> wipe(String uid) async {
    if (_offline<void>() case final failed?) return failed;
    for (final threadId in [...?_rows[uid]?.keys]) {
      final thread = _threads[threadId];
      if (thread == null) continue;
      if (thread.kind == ChatKind.group && thread.members.length > 1) {
        await remove(threadId, uid, uid);
        continue;
      }
      for (final id in thread.members) {
        _rows[id]?.remove(threadId);
        _told(id);
      }
      _threads.remove(threadId);
      _live.forget(threadId);
      _members.remove(threadId);
      _messages.remove(threadId);
      _pairs.removeWhere((_, t) => t == threadId);
    }
    _rows.remove(uid);
    return const ChatOk(null);
  }
}
