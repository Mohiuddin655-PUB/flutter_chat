import '../delegates/chat_local.dart';
import '../models/inbox_entry.dart';
import '../models/inbox_marks.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';

/// The phone's copy in memory only (gone when the app is): the default [ChatLocal].
class MemoryLocal implements ChatLocal {
  final _inbox = <String, List<InboxEntry>>{};
  final _messages = <String, Map<String, Map<String, Message>>>{};
  final _synced = <String, Map<String, int>>{};
  final _outbox = <String, List<OutboxItem>>{};
  final _marks = <String, InboxMarks>{};
  final _leases = <String, ({String runner, DateTime until})>{};

  @override
  Future<List<InboxEntry>> inbox(String uid) async => [...?_inbox[uid]];

  @override
  Future<void> saveInbox(String uid, List<InboxEntry> rows) async => _inbox[uid] = [...rows];

  @override
  Future<List<Message>> messages(String uid, String threadId, {int? before, required int limit}) async {
    final all = [...?_messages[uid]?[threadId]?.values]..sort((a, b) => _order(a).compareTo(_order(b)));
    final earlier = before == null ? all : all.where((m) => m.seq > 0 && m.seq < before).toList();
    return earlier.length > limit ? earlier.sublist(earlier.length - limit) : earlier;
  }

  /// Sent ones by seq; ones not sent yet after them, by when they were written.
  static num _order(Message m) => m.seq > 0 ? m.seq : double.maxFinite + m.at.millisecondsSinceEpoch;

  @override
  Future<void> saveMessages(String uid, String threadId, List<Message> messages) async {
    final kept = (_messages[uid] ??= {})[threadId] ??= {};
    for (final m in messages) {
      kept[m.id] = m;
    }
  }

  @override
  Future<void> removeMessages(String uid, String threadId, List<String> ids) async {
    final kept = _messages[uid]?[threadId];
    for (final id in ids) {
      kept?.remove(id);
    }
  }

  @override
  Future<void> forget(String uid, String threadId) async {
    _messages[uid]?.remove(threadId);
    _synced[uid]?.remove(threadId);
  }

  @override
  Future<List<Message>> search(String uid, String text, {String? threadId, required int limit}) async {
    final needle = text.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final threads = threadId == null ? [...?_messages[uid]?.values] : [?_messages[uid]?[threadId]];
    final found = [
      for (final kept in threads)
        for (final m in kept.values)
          if (m.content.words.toLowerCase().contains(needle)) m,
    ]..sort((a, b) => b.at.compareTo(a.at));
    return found.take(limit).toList();
  }

  @override
  Future<int> synced(String uid, String threadId) async => _synced[uid]?[threadId] ?? 0;

  @override
  Future<void> saveSynced(String uid, String threadId, int seq) async => (_synced[uid] ??= {})[threadId] = seq;

  @override
  Future<List<OutboxItem>> outbox(String uid) async => [...?_outbox[uid]];

  @override
  Future<void> saveOutbox(String uid, List<OutboxItem> items) async => _outbox[uid] = [...items];

  @override
  Future<List<OutboxItem>> changeOutbox(String uid, List<OutboxItem> Function(List<OutboxItem> kept) change) async =>
      _outbox[uid] = [...change([...?_outbox[uid]])];

  @override
  Future<InboxMarks> marks(String uid) async => _marks[uid] ?? const InboxMarks();

  @override
  Future<void> saveMarks(String uid, InboxMarks marks) async => _marks[uid] = marks;

  /// Memory keeps no files: the phone's own path is used as it is.
  @override
  Future<String> keepFile(String uid, String path) async => path;

  @override
  Future<void> dropFile(String uid, String path) async {}

  @override
  Future<bool> lease(String uid, String runner, {required DateTime until}) async {
    final held = _leases[uid];
    if (held != null && held.runner != runner && held.until.isAfter(DateTime.now())) return false;
    _leases[uid] = (runner: runner, until: until);
    return true;
  }

  @override
  Future<void> release(String uid, String runner) async {
    if (_leases[uid]?.runner == runner) _leases.remove(uid);
  }

  @override
  Future<void> clear(String uid) async {
    _inbox.remove(uid);
    _messages.remove(uid);
    _synced.remove(uid);
    _outbox.remove(uid);
    _marks.remove(uid);
  }
}
