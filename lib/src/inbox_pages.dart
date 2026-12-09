part of 'inbox.dart';

/// [Inbox] beyond its live page, as messengers keep it at any size: the newest rows kept on this phone, down to the
/// oldest read so far (every row from there up is kept, so the next page starts after it, read once); at most
/// [ChatLimits.inboxKept] of them (pinned ones on top of that), the oldest let go first and read again when scrolled to.
/// Kept rows stay in step through only what changed or was removed since ([sync]); never heard live, so a long inbox
/// keeps one listener of one page.
mixin _InboxPages {
  ChatSession? get _s;
  Map<ChatRemote, Map<String, InboxEntry>> get _rows;
  ValueNotifier<InboxMarks> get _marks;
  int get _window;
  bool get _full;
  abstract bool _olderDone;
  abstract bool _loading;
  Set<String> get _live;
  void Function(InboxEntry row)? get onRow;
  void _listen();
  Future<void> _show();

  /// How far back a [sync] reads before the newest change kept: a change written with a slightly older server time
  /// (sent before the last read, kept after) isn't missed.
  static const _overlap = Duration(minutes: 2);

  /// The most rows a [sync] reads at once.
  static const _changesPage = 100;

  /// How often a [sync] reads the kept rows again, and where it keeps when it last did; where it keeps whether every
  /// row is kept (the phone's store, under names no chat can have).
  static const _fullEvery = Duration(days: 1);
  static const _fullKey = '~inbox';
  static const _doneKey = '~inboxDone';

  /// How long a removed-chat mark is kept: far longer than [_fullEvery], so a phone that syncs only changes still sees it.
  static const _removedKept = Duration(days: 30);

  /// The app server's rows kept on this phone.
  Map<String, InboxEntry> _kept(ChatSession s) => _rows.putIfAbsent(s.config.remote, () => {});

  /// In step with the server: the first time (nothing kept that says when it changed), and once a day after (rows an
  /// older app version changed say nothing of it), the kept rows are read again, a page at a time down to the oldest
  /// kept; else only the rows changed since the newest change kept, and the chats removed since (dropped). A launch,
  /// the app coming back to the front and the connection coming back each sync.
  Future<void> sync() async {
    final s = _s;
    if (s == null || _loading) return;
    final newest = _newest(s);
    final full = await kept(s.config, 'inbox full', () => s.config.local.synced(s.uid, _fullKey), 0);
    if (newest != null && DateTime.now().millisecondsSinceEpoch - full <= _fullEvery.inMilliseconds) return _changes(s, newest);
    _loading = true;
    try {
      if (await _readKept(s)) {
        await quietly(s.config, 'inbox full', () => s.config.local.saveSynced(s.uid, _fullKey, DateTime.now().millisecondsSinceEpoch));
        // Marks a phone no longer needs: it has just read its rows again.
        await guard<void>(s.config, 'inbox forget removed', () => s.config.remote.inboxForgetRemoved(s.uid, before: DateTime.now().subtract(_removedKept)));
      }
    } finally {
      _loading = false;
    }
    await _show();
  }

  /// The rows changed since [newest] (the newest change kept), and the chats removed since (dropped), read once.
  Future<void> _changes(ChatSession s, DateTime newest) async {
    _loading = true;
    try {
      final since = newest.subtract(_overlap);
      var from = since;
      while (identical(_s, s)) {
        final got = await guard<List<InboxEntry>>(s.config, 'inbox sync', () => s.config.remote.inboxChanged(s.uid, since: from, limit: _changesPage));
        if (got case ChatFailed()) return;
        final rows = (got as ChatOk<List<InboxEntry>>).value;
        _merge(s, rows, fresh: false);
        if (rows.length < _changesPage) break;
        from = rows.last.updated ?? from;
      }
      final removed = await guard<List<String>>(s.config, 'inbox removed', () => s.config.remote.inboxRemoved(s.uid, since: since, limit: _changesPage));
      if (removed case ChatOk(:final value)) await _drop(s, value);
      await _save(s);
      await _show();
    } finally {
      _loading = false;
    }
  }

  DateTime? _newest(ChatSession s) => _kept(s).values.map((r) => r.updated).nonNulls.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  /// The next older page, after the oldest row kept, read once; false when there are no more, or while one is on the way.
  Future<bool> more() async {
    final s = _s;
    if (s == null || _full || _olderDone || _loading) return false;
    _loading = true;
    try {
      final oldest = _oldest(s);
      final value = await _page(s, oldest == null ? null : s.config.remote.inboxAfter(oldest));
      if (value == null) return false;
      final added = _merge(s, value.items, fresh: false, paged: true);
      await _done(s, value.next == null);
      await _save(s);
      await _show();
      return added;
    } finally {
      _loading = false;
    }
  }

  /// A pull to refresh: the newest page listened to again, and only the rows changed or removed since the newest kept,
  /// as messengers do; never every row, which [sync] reads in the background (a launch, back to the front, back online).
  Future<void> refresh() async {
    _listen();
    final s = _s, newest = s == null ? null : _newest(s);
    if (s != null && newest != null && !_full && !_loading) await _changes(s, newest);
    await _show();
  }

  /// The kept rows read again, a page at a time from the newest down to the oldest kept, each replacing what was kept;
  /// a row kept in that range and not read (outside the live page) is gone. False when it couldn't finish.
  Future<bool> _readKept(ChatSession s) async {
    final oldest = _oldest(s), heard = <String>{};
    InboxEntry? last;
    String? after;
    do {
      final value = await _page(s, after);
      if (value == null || !identical(_s, s)) return false;
      _merge(s, value.items, fresh: true);
      heard.addAll(value.items.map((r) => r.threadId));
      last = value.items.lastOrNull ?? last;
      after = value.next;
      if (after == null) await _done(s, true);
    } while (after != null && oldest != null && last != null && !_older(last, oldest));
    // Rows are left past the kept ones: scrolling reads them, whatever was remembered before.
    if (after != null) await _done(s, false);
    await _drop(s, [
      for (final r in _kept(s).values)
        if (!heard.contains(r.threadId) && !_live.contains(r.threadId) && (after == null || (last != null && !_older(r, last)))) r.threadId,
    ]);
    await _save(s);
    return true;
  }

  /// Kept rows past [ChatLimits.inboxKept] let go, the oldest first (pinned ones stay); scrolling reads them again.
  /// Only as a session starts: rows scrolled to meanwhile stay until the next launch.
  Future<void> _trim(ChatSession s) async {
    final tail = _tail(s);
    final cap = s.config.limits.inboxKept;
    if (tail.length <= cap) return;
    final kept = _kept(s);
    for (final r in tail.skip(cap)) {
      kept.remove(r.threadId);
    }
    // Saved before anything reads them again (a second start), so none is taken for kept or all read.
    await _done(s, false);
    await _save(s);
  }

  /// The kept rows that make the read range (pinned ones are kept apart), the newest first.
  List<InboxEntry> _tail(ChatSession s) {
    final pinned = _marks.value.pinned;
    return [for (final r in _kept(s).values) if (!pinned.contains(r.threadId)) r]..sort((a, b) => _older(a, b) ? 1 : -1);
  }

  /// The oldest row of the read range: the next page starts after it.
  InboxEntry? _oldest(ChatSession s) => _tail(s).lastOrNull;

  /// [a] comes after [b] in the server's order (newest first; the same time by thread).
  static bool _older(InboxEntry a, InboxEntry b) => a.at.isBefore(b.at) || (a.at == b.at && a.threadId.compareTo(b.threadId) < 0);

  /// Whether every row is kept, remembered on the phone so a launch doesn't read past the end again.
  Future<void> _done(ChatSession s, bool done) async {
    if (_olderDone == done) return;
    _olderDone = done;
    await quietly(s.config, 'inbox done', () => s.config.local.saveSynced(s.uid, _doneKey, done ? 1 : 0));
  }

  /// [ids] gone from the kept inbox, with what this phone kept of them.
  Future<void> _drop(ChatSession s, List<String> ids) async {
    final kept = _kept(s);
    for (final id in ids) {
      if (kept.remove(id) == null) continue;
      await quietly(s.config, 'inbox forget', () => s.config.local.forget(s.uid, id));
    }
  }

  Future<ChatPage<InboxEntry>?> _page(ChatSession s, String? after) async {
    final page = await guard<ChatPage<InboxEntry>>(s.config, 'inbox page', () => s.config.remote.inbox(s.uid, after: after, limit: _window));
    if (page case ChatOk(:final value) when identical(_s, s)) return value;
    return null;
  }

  /// [rows] merged in; true when one wasn't there yet. [fresh]: they replace what was kept; else a row kept that is
  /// newer (heard live since) stays. A changed row older than the read range isn't kept: its page brings it ([paged]).
  bool _merge(ChatSession s, List<InboxEntry> rows, {required bool fresh, bool paged = false}) {
    final kept = _kept(s), oldest = fresh || paged || _olderDone ? null : _oldest(s);
    var added = false;
    for (final r in rows) {
      final had = kept[r.threadId];
      if (had == null && oldest != null && _older(r, oldest)) continue;
      if (had == null) added = true;
      final newer = had == null || fresh || r.seq > had.seq || (r.updated != null && (had.updated == null || r.updated!.isAfter(had.updated!)));
      if (!newer || had == r) continue;
      kept[r.threadId] = r;
      onRow?.call(r);
    }
    return added;
  }

  Future<void> _save(ChatSession s) => quietly(s.config, 'inbox save', () => s.config.local.saveInbox(s.uid, [..._kept(s).values]));
}
