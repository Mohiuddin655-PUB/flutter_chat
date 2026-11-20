import 'dart:async';

import 'package:flutter/foundation.dart';

import 'core/guard.dart';
import 'core/session.dart';
import 'delegates/chat_remote.dart';
import 'models/chat_person.dart';
import 'models/chat_thread.dart';
import 'models/inbox_entry.dart';
import 'models/inbox_marks.dart';

/// The signed-in user's chats, made by [Messaging]: what this phone kept at once, then the server's newest rows as
/// they change (more as the list scrolls), with the extensions' rows merged in; pinned first, then the newest; rows
/// with someone blocked, and hidden ones, left out (a hidden one comes back with its next message).
class Inbox {
  /// An empty inbox; [Messaging] starts it for whoever signs in.
  Inbox();

  /// The signed-in account's session; null while nobody is (the inbox is then empty). One inbox for the app: what
  /// listens to it keeps hearing it across logins.
  ChatSession? _s;

  final _chats = ValueNotifier<List<InboxEntry>>(const []);
  final _unread = ValueNotifier<int>(0);
  final _marks = ValueNotifier<InboxMarks>(const InboxMarks());

  /// The rows to show.
  ValueListenable<List<InboxEntry>> get chats => _chats;

  /// How many chats have something the user hasn't seen (or flagged), not counting muted ones.
  ValueListenable<int> get unread => _unread;

  /// What the user set on their rows (pinned, muted, flagged, hidden).
  ValueListenable<InboxMarks> get marks => _marks;

  /// Rows by thread, as the servers last gave them (the app's server, then each extension).
  final _rows = <ChatRemote, Map<String, InboxEntry>>{};
  final _subs = <StreamSubscription<List<InboxEntry>>>[];
  Set<String> _blocked = const {};
  int _window = 0;
  bool _full = false;
  Timer? _again;

  /// Asks again for people not known yet (their ChatPeople call failed: offline, say).
  Timer? _peopleAgain;

  /// Called by [Messaging] when a row changes (an open chat follows its row).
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
    await _show();
    _listen();
  }

  void _listen() {
    final s = _s;
    if (s == null || s.ended) return;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    for (final remote in [s.config.remote, for (final e in s.config.extensions) e.remote]) {
      _subs.add(remote.watchInbox(s.uid, limit: _window).listen((rows) => unawaited(_heard(remote, rows)), onError: (Object e, StackTrace st) {
        tell(s.config, e, st, 'inbox watch');
        _again?.cancel();
        _again = Timer(const Duration(seconds: 5), _listen);
      }));
    }
  }

  Future<void> _heard(ChatRemote remote, List<InboxEntry> rows) async {
    final s = _s;
    if (s == null || s.ended) return;
    final before = _rows[remote] ?? const {};
    if (remote == s.config.remote) _full = rows.length < _window;
    // A hidden row comes back with its next message.
    final back = {for (final r in rows) if (_marks.value.hidden.contains(r.threadId) && r.seq > (before[r.threadId]?.seq ?? r.seq)) r.threadId};
    if (back.isNotEmpty) await _mark(_marks.value.copyWith(hidden: {..._marks.value.hidden}..removeAll(back)));
    // The rows heard are all of them down to the oldest heard (all of them when fewer than asked): one kept from
    // that range and not heard any more was taken away (the user left, was taken out, or the chat was wiped).
    final complete = rows.length < _window;
    final oldest = rows.isEmpty ? null : rows.map((r) => r.at).reduce((a, b) => a.isBefore(b) ? a : b);
    final gone = [
      for (final r in before.values)
        if (!rows.any((x) => x.threadId == r.threadId) && (complete || (oldest != null && !r.at.isBefore(oldest)))) r.threadId,
    ];
    _rows[remote] = {
      for (final r in before.values)
        if (!gone.contains(r.threadId)) r.threadId: r,
      for (final r in rows) r.threadId: r,
    };
    for (final id in gone) {
      await quietly(s.config, 'inbox forget', () => s.config.local.forget(s.uid, id));
    }
    for (final r in rows) {
      if (before[r.threadId] != r) onRow?.call(r);
    }
    if (remote == s.config.remote) await quietly(s.config, 'inbox save', () => s.config.local.saveInbox(s.uid, [..._rows[remote]!.values]));
    await _show();
  }

  Future<void> _show() async {
    final s = _s;
    if (s == null) return;
    final all = [for (final rows in _rows.values) ...rows.values];
    final partners = {for (final r in all) ?r.partner};
    try {
      _blocked = await s.config.blocks.among(s.uid, partners);
    } on Object catch (error, stack) {
      tell(s.config, error, stack, 'inbox blocks');
    }
    await _knowPeople(s, partners);
    _peopleAgain?.cancel();
    if (s.config.people != null && partners.any((p) => !_people.containsKey(p))) {
      _peopleAgain = Timer(const Duration(seconds: 5), () => unawaited(_show()));
    }
    final marks = _marks.value, now = DateTime.now();
    final shown = [
      for (final r in all)
        if (!marks.hidden.contains(r.threadId) && !(r.kind == ChatKind.thread && _blocked.contains(r.partner))) r.copyWith(person: _people[r.partner]),
    ]..sort((a, b) {
      final pinned = (marks.pinned.contains(b.threadId) ? 1 : 0) - (marks.pinned.contains(a.threadId) ? 1 : 0);
      return pinned != 0 ? pinned : b.at.compareTo(a.at);
    });
    _chats.value = shown;
    _unread.value = shown.where((r) => (r.unread > 0 || marks.flagged.contains(r.threadId)) && !marks.isMuted(r.threadId, now)).length;
  }

  /// Who the rows' partners are, as the app's ChatPeople told; each asked once until a refresh.
  final _people = <String, ChatPerson>{};

  Future<void> _knowPeople(ChatSession s, Set<String> ids) async {
    final people = s.config.people;
    final unknown = [for (final id in ids) if (!_people.containsKey(id)) id];
    if (people == null || unknown.isEmpty) return;
    try {
      // A call that never answers would stop the rows from ever showing their people.
      _people.addAll(await people.people(unknown).timeout(s.config.limits.timeout));
    } on Object catch (error, stack) {
      tell(s.config, error, stack, 'inbox people');
    }
  }

  /// [id] as the app's ChatPeople told, when known.
  ChatPerson? person(String id) => _people[id];

  /// The next older rows; false when there are no more.
  Future<bool> more() async {
    final s = _s;
    if (s == null || _full) return false;
    _window += s.config.limits.inbox;
    _listen();
    return true;
  }

  /// Everything heard again (after being offline, or a pull to refresh).
  Future<void> refresh() async {
    // People asked again (the app's own cache says what changed).
    _people.clear();
    _listen();
    await _show();
  }

  /// Shown above the others.
  Future<void> pin(String id) => _mark(_marks.value.copyWith(pinned: {..._marks.value.pinned, id}));
  /// Not shown above the others any more.
  Future<void> unpin(String id) => _mark(_marks.value.copyWith(pinned: {..._marks.value.pinned}..remove(id)));

  /// Muted until [until] (for good when null): no notification, and not counted in [unread].
  Future<void> mute(String id, {DateTime? until}) => _mark(_marks.value.copyWith(muted: {..._marks.value.muted, id: until}));
  /// Notified and counted again.
  Future<void> unmute(String id) => _mark(_marks.value.copyWith(muted: {..._marks.value.muted}..remove(id)));

  /// Shown as unread again, until the chat is opened.
  Future<void> flag(String id) => _mark(_marks.value.copyWith(flagged: {..._marks.value.flagged, id}));
  /// Not shown as unread any more (opened).
  Future<void> unflag(String id) => _marks.value.flagged.contains(id) ? _mark(_marks.value.copyWith(flagged: {..._marks.value.flagged}..remove(id))) : Future.value();

  /// Off this user's inbox (nothing on the server), until its next message.
  Future<void> hide(String id) => _mark(_marks.value.copyWith(hidden: {..._marks.value.hidden, id}));

  Future<void> _mark(InboxMarks marks) async {
    final s = _s;
    if (s == null) return;
    _marks.value = marks;
    await quietly(s.config, 'inbox marks', () => s.config.local.saveMarks(s.uid, marks));
    await _show();
  }

  /// Nobody's any more: everything shown goes.
  void close() {
    _again?.cancel();
    _peopleAgain?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _s = null;
    _rows.clear();
    _full = false;
    _chats.value = const [];
    _unread.value = 0;
    _marks.value = const InboxMarks();
    _people.clear();
  }
}
