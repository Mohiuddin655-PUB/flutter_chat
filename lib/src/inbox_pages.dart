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

  /// The app server's rows kept on this phone.
  Map<String, InboxEntry> _kept(ChatSession s) => _rows.putIfAbsent(s.config.remote, () => {});

  /// In step with the server: the first time (nothing kept that says when it changed) every row is read, a page at a
  /// time; after that only the rows changed since the newest change kept. A launch, the app coming back to the front
  /// and the connection coming back each sync; a row taken away (left, wiped) goes with the live page or a [refresh].
  Future<void> sync() async {
    final s = _s;
    if (s == null || _loading) return;
    final newest = _kept(s).values.map((r) => r.updated).nonNulls.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (newest == null) {
      while (await more()) {}
      return;
    }
    // The whole inbox is kept already: scrolling reads nothing more.
    _olderDone = true;
    _loading = true;
    try {
      var since = newest.subtract(_overlap);
      while (identical(_s, s)) {
        final got = await guard<List<InboxEntry>>(s.config, 'inbox sync', () => s.config.remote.inboxChanged(s.uid, since: since, limit: _changesPage));
        if (got case ChatFailed()) return;
        final rows = (got as ChatOk<List<InboxEntry>>).value;
        _merge(s, rows, fresh: false);
        if (rows.length < _changesPage) break;
        since = rows.last.updated ?? since;
      }
      await _save(s);
      await _show();
    } finally {
      _loading = false;
    }
  }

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

  /// A pull to refresh: the newest page listened to again, and every row read again, a page at a time, so each is
  /// fresh and a row taken away meanwhile goes.
  Future<void> refresh() async {
    _listen();
    final s = _s;
    if (s == null || _loading || _full) return _show();
    _loading = true;
    try {
      final heard = <String>{};
      String? after;
      do {
        final value = await _page(s, after);
        if (value == null || !identical(_s, s)) return;
        _merge(s, value.items, fresh: true);
        heard.addAll(value.items.map((r) => r.threadId));
        after = value.next;
      } while (after != null);
      _kept(s).removeWhere((id, _) => !heard.contains(id) && !_live.contains(id));
      _next = null;
      _olderDone = true;
      await _save(s);
    } finally {
      _loading = false;
    }
    await _show();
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
