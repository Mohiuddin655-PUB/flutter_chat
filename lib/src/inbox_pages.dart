part of 'inbox.dart';

/// [Inbox] beyond its live page: the whole inbox kept on this phone, read in full once (a page at a time), then only
/// the rows changed since ([sync]); never heard live, so a long inbox keeps one listener of one page.
mixin _InboxPages {
  ChatSession? get _s;
  Map<ChatRemote, Map<String, InboxEntry>> get _rows;
  int get _window;
  bool get _full;
  abstract String? _next;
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

  /// How often a [sync] reads every row again, and where it keeps when it last did (the phone's store, under a name no
  /// chat can have, as a time in milliseconds).
  static const _fullEvery = Duration(days: 1);
  static const _fullKey = '~inbox';

  /// How long a removed-chat mark is kept: far longer than [_fullEvery], so a phone that syncs only changes still sees it.
  static const _removedKept = Duration(days: 30);

  /// The app server's rows kept on this phone.
  Map<String, InboxEntry> _kept(ChatSession s) => _rows.putIfAbsent(s.config.remote, () => {});

  /// In step with the server: the first time (nothing kept that says when it changed), and once a day after (rows an
  /// older app version changed say nothing of it), every row is read again, a page at a time; else only the rows
  /// changed since the newest change kept, and the chats removed since (dropped). A launch, the app coming back to the
  /// front and the connection coming back each sync.
  Future<void> sync() async {
    final s = _s;
    if (s == null || _loading) return;
    final newest = _newest(s);
    final full = await kept(s.config, 'inbox full', () => s.config.local.synced(s.uid, _fullKey), 0);
    if (newest == null || DateTime.now().millisecondsSinceEpoch - full > _fullEvery.inMilliseconds) {
      _loading = true;
      try {
        if (await _readAll(s)) {
          await quietly(s.config, 'inbox full', () => s.config.local.saveSynced(s.uid, _fullKey, DateTime.now().millisecondsSinceEpoch));
          // Marks a phone no longer needs: it has just read every row.
          await guard<void>(s.config, 'inbox forget removed', () => s.config.remote.inboxForgetRemoved(s.uid, before: DateTime.now().subtract(_removedKept)));
        }
      } finally {
        _loading = false;
      }
      return _show();
    }
    // The whole inbox is kept already: scrolling reads nothing more.
    _olderDone = true;
    await _changes(s, newest);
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

  /// The next older page of the app server's rows, read once; false when there are no more, or while one is on the
  /// way. The first read starts from the newest (a page the live one already has), so it goes on to the next.
  Future<bool> more() async {
    final s = _s;
    if (s == null || _full || _olderDone || _loading) return false;
    _loading = true;
    try {
      var added = false;
      while (!added && !_olderDone && identical(_s, s)) {
        final value = await _page(s, _next);
        if (value == null) return false;
        added = _merge(s, value.items, fresh: false);
        _next = value.next;
        _olderDone = value.next == null;
      }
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

  /// Every row read again, a page at a time, each replacing what was kept; a row kept and not read (outside the live
  /// page) is gone. False when it couldn't finish.
  Future<bool> _readAll(ChatSession s) async {
    final heard = <String>{};
    String? after;
    do {
      final value = await _page(s, after);
      if (value == null || !identical(_s, s)) return false;
      _merge(s, value.items, fresh: true);
      heard.addAll(value.items.map((r) => r.threadId));
      after = value.next;
    } while (after != null);
    await _drop(s, [for (final id in _kept(s).keys) if (!heard.contains(id) && !_live.contains(id)) id]);
    _next = null;
    _olderDone = true;
    await _save(s);
    return true;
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
  /// newer (heard live since) stays.
  bool _merge(ChatSession s, List<InboxEntry> rows, {required bool fresh}) {
    final kept = _kept(s);
    var added = false;
    for (final r in rows) {
      final had = kept[r.threadId];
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
