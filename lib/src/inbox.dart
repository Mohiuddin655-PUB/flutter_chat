import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';

import 'core/backoff.dart';
import 'core/guard.dart';
import 'core/session.dart';
import 'delegates/chat_remote.dart';
import 'models/inbox_entry.dart';
import 'models/inbox_marks.dart';
import 'models/chat_page.dart';
import 'models/chat_result.dart';

part 'inbox_marking.dart';
part 'inbox_pages.dart';

/// The signed-in user's chats, made by [Messaging]: what this phone kept at once, then the server's newest page heard
/// live, and older pages read once each as the list scrolls ([more]); with the extensions' rows merged in; pinned
/// first, then the newest; hidden ones left out (a hidden one comes back with its next message). A chat with someone
/// blocked stays. An older chat's new message brings it into the newest page, where it is heard live again.
class Inbox with _InboxMarking, _InboxPages {
  /// An empty inbox; [Messaging] starts it for whoever signs in.
  Inbox();

  /// The signed-in account's session; null while nobody is (the inbox is then empty). One inbox for the app: what
  /// listens to it keeps hearing it across logins.
  @override
  ChatSession? _s;

  final _chats = ValueNotifier<List<InboxEntry>>(const []);
  final _hidden = ValueNotifier<List<InboxEntry>>(const []);
  final _unread = ValueNotifier<int>(0);
  @override
  final _marks = ValueNotifier<InboxMarks>(const InboxMarks());

  /// The rows to show.
  ValueListenable<List<InboxEntry>> get chats => _chats;

  /// The rows kept but not shown (hidden, or deleted for the user with nothing newer), newest first: for a search
  /// over every chat.
  ValueListenable<List<InboxEntry>> get hidden => _hidden;

  /// How many chats have something the user hasn't seen (or flagged), not counting muted ones.
  ValueListenable<int> get unread => _unread;

  /// What the user set on their rows (pinned, muted, flagged, hidden).
  ValueListenable<InboxMarks> get marks => _marks;

  /// Rows by thread, as the servers last gave them (the app's server, then each extension).
  @override
  final _rows = <ChatRemote, Map<String, InboxEntry>>{};
  final _subs = <StreamSubscription<ChatPage<InboxEntry>>>[];

  /// The newest rows, heard live: one page; [_full] when it holds every row (no older ones), [_live] its threads.
  @override
  int _window = 0;
  @override
  bool _full = false;
  @override
  Set<String> _live = const {};

  /// Older pages ([more]): whether all are kept, and whether one is on the way (another [more] then does nothing).
  @override
  bool _olderDone = false;
  @override
  bool _loading = false;
  @override
  int _reached = 0;
  @override
  bool _behind = false;
  @override
  bool _wanted = false;
  Timer? _again;
  final _backoff = Backoff();

  /// Called by [Messaging] when a row changes (an open chat follows its row).
  @override
  void Function(InboxEntry row)? onRow;

  /// Chat [threadId]'s row, when the inbox has it.
  InboxEntry? row(String threadId) => _chats.value.where((r) => r.threadId == threadId).firstOrNull ?? _find(threadId);

  InboxEntry? _find(String threadId) {
    for (final rows in _rows.values) {
      if (rows[threadId] case final row?) return row;
    }
    return null;
  }

  /// [s]'s inbox: what the phone kept at once, then the server's.
  Future<void> start(ChatSession s) async {
    close();
    _s = s;
    _window = s.config.limits.inbox;
    _marks.value = await kept(s.config, 'inbox marks', () => s.config.local.marks(s.uid), const InboxMarks());
    final rows = await kept(s.config, 'inbox kept', () => s.config.local.inbox(s.uid), const <InboxEntry>[]);
    _rows[s.config.remote] = {for (final r in rows) r.threadId: r};
    _olderDone = await kept(s.config, 'inbox done', () => s.config.local.synced(s.uid, _InboxPages._doneKey), 0) == 1;
    _reached = await kept(s.config, 'inbox reached', () => s.config.local.synced(s.uid, _InboxPages._reachedKey), 0);
    await _trim(s);
    await _show();
    _listen();
  }

  @override
  void _listen() {
    final s = _s;
    if (s == null || s.ended) return;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    for (final remote in [s.config.remote, for (final e in s.config.extensions) e.remote]) {
      _subs.add(
        remote
            .watchInbox(s.uid, limit: _window)
            .listen(
              (page) {
                _backoff.reset();
                unawaited(_heard(remote, page));
              },
              onError: (Object e, StackTrace st) {
                tell(s.config, e, st, 'inbox watch');
                _again?.cancel();
                _again = Timer(_backoff.next(), _listen);
              },
            ),
      );
    }
  }

  Future<void> _heard(ChatRemote remote, ChatPage<InboxEntry> page) async {
    final s = _s;
    if (s == null || s.ended) return;
    // Whether these are all the rows is the server's to say: it may leave some out, so fewer than asked isn't the end.
    final rows = page.items, complete = page.last;
    final before = _rows[remote] ?? const {};
    if (remote == s.config.remote) {
      _full = complete;
      _live = {for (final r in rows) r.threadId};
    }
    // A hidden row comes back with its next message.
    final back = {
      for (final r in rows)
        if (_marks.value.hidden.contains(r.threadId) && r.seq > (before[r.threadId]?.seq ?? r.seq)) r.threadId,
    };
    if (back.isNotEmpty) await _mark(_marks.value.copyWith(hidden: {..._marks.value.hidden}..removeAll(back)));
    // The rows heard are all of them down to the oldest heard (every row when [complete]): one kept from that range
    // and not heard any more was taken away (the user left, was taken out, or the chat was wiped).
    final oldest = rows.isEmpty ? null : rows.map((r) => r.at).reduce((a, b) => a.isBefore(b) ? a : b);
    final heard = {for (final r in rows) r.threadId};
    final gone = {
      for (final r in before.values)
        if (!heard.contains(r.threadId) && (complete || (oldest != null && !r.at.isBefore(oldest)))) r.threadId,
    };
    _rows[remote] = {
      for (final r in before.values)
        if (!gone.contains(r.threadId)) r.threadId: r,
      for (final r in rows) r.threadId: r,
    };
    for (final id in gone) {
      await quietly(s.config, 'inbox forget', () => s.config.local.forget(s.uid, id));
    }
    for (final r in rows) {
      // Deleted for the user on another phone of theirs: what this one kept of it goes too.
      if (r.clearedSeq > (before[r.threadId]?.clearedSeq ?? r.clearedSeq)) await quietly(s.config, 'inbox forget', () => s.config.local.forget(s.uid, r.threadId));
      // Each row heard is passed on as before, even one equal to the last (an open chat may catch up on it).
      if (!identical(before[r.threadId], r)) onRow?.call(r);
    }
    if (remote == s.config.remote) await _save(s);
    await _show();
    if (remote == s.config.remote && identical(_s, s)) await _resume();
  }

  @override
  Future<void> _show() async {
    final s = _s;
    if (s == null) return;
    final all = [for (final rows in _rows.values) ...rows.values];
    // A chat with someone blocked stays, as messengers keep it (the app says so on its row); hidden ones go.
    final marks = _marks.value, now = DateTime.now();
    final shown =
        [
          for (final r in all)
            if (!marks.hidden.contains(r.threadId) && !r.cleared) r,
        ]..sort((a, b) {
          final pinned = (marks.pinned.contains(b.threadId) ? 1 : 0) - (marks.pinned.contains(a.threadId) ? 1 : 0);
          return pinned != 0 ? pinned : b.at.compareTo(a.at);
        });
    _chats.value = shown;
    _hidden.value = [
      for (final r in all)
        if (marks.hidden.contains(r.threadId) || r.cleared) r,
    ]..sort((a, b) => b.at.compareTo(a.at));
    _unread.value = shown.where((r) => (r.unread > 0 || marks.flagged.contains(r.threadId)) && !marks.isMuted(r.threadId, now)).length;
  }

  /// Chat [id] deleted for the user up to [seq], on this phone at once (the app writes it on their own row): its row
  /// leaves the list, an open chat drops what it showed, and what this phone kept of it goes.
  Future<void> cleared(String id, int seq) async {
    final s = _s;
    if (s == null) return;
    for (final rows in _rows.values) {
      final row = rows[id];
      if (row == null || seq <= row.clearedSeq) continue;
      onRow?.call(rows[id] = row.copyWith(clearedSeq: seq, unread: 0, readSeq: seq));
    }
    await quietly(s.config, 'inbox forget', () => s.config.local.forget(s.uid, id));
    await _save(s);
    await _show();
  }

  /// Nobody's any more: everything shown goes.
  void close() {
    _again?.cancel();
    _backoff.reset();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _s = null;
    _rows.clear();
    _full = false;
    _olderDone = false;
    _live = const {};
    _loading = false;
    _reached = 0;
    _behind = false;
    _wanted = false;
    _chats.value = const [];
    _hidden.value = const [];
    _unread.value = 0;
    _marks.value = const InboxMarks();
  }
}
