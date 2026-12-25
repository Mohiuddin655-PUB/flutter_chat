part of 'inbox.dart';

/// [Inbox] beyond its live page, as messengers keep it at any size: the newest rows kept on this phone, down to the
/// oldest read so far (every row from there up is kept, so the next page starts after it, read once); at most
/// [ChatLimits.inboxKept] of them (pinned ones on top of that), the oldest let go first and read again when scrolled to.
/// Kept rows stay in step through only what changed or was removed since ([sync]), never by reading every row again;
/// never heard live, so a long inbox keeps one listener of one page.
mixin _InboxPages {
  ChatSession? get _s;
  Map<ChatRemote, Map<String, InboxEntry>> get _rows;
  ValueNotifier<InboxMarks> get _marks;
  int get _window;
  bool get _full;
  abstract bool _olderDone;
  abstract bool _loading;

  /// The newest change (the server's time) up to which every change was read, 0 before the first: only a [_changes] that
  /// ended moves it. The newest row kept can't say it: rows heard live jump past what changed while the phone was away.
  abstract int _reached;

  /// A [sync] or a page ([more]) that failed, or was asked while another read was on the way: done by [_resume].
  abstract bool _behind;
  abstract bool _wanted;
  Set<String> get _live;
  void Function(InboxEntry row)? get onRow;
  void _listen();
  Future<void> _show();

  /// How far back a [sync] reads before [_reached]: a change written with a slightly older server time
  /// (sent before the last read, kept after) isn't missed.
  static const _overlap = Duration(minutes: 2);

  /// The most rows a [sync] reads at once.
  static const _changesPage = 100;

  /// Where the phone keeps when it was last in step with the server, when it last let the server forget old removed
  /// marks, and whether every row is kept (the phone's store, under names no chat can have).
  static const _syncedKey = '~inbox';
  static const _forgotKey = '~inboxForgot';
  static const _reachedKey = '~inboxReached';
  // Renamed in 5.7.0 and 6.0.0: an older version took a short page for the end, and let go the older rows with this
  // still set, so every phone reads past it once more.
  static const _doneKey = '~inboxDone3';

  /// How long a removed-chat mark is kept: a phone away longer can't learn every row removed meanwhile, so it starts
  /// again from the newest page.
  static const _removedKept = Duration(days: 30);

  /// How often a phone lets the server forget removed marks older than [_removedKept].
  static const _forgetEvery = Duration(days: 1);

  /// The app server's rows kept on this phone.
  Map<String, InboxEntry> _kept(ChatSession s) => _rows.putIfAbsent(s.config.remote, () => {});

  /// In step with the server, as messengers do at any size: only the rows changed since [_reached], and the chats
  /// removed since (dropped); not every row, as every change to a row says when it was made (the rules see to it), but
  /// once, while [_reached] isn't known. A phone away longer than removed marks are kept starts again from the newest page. A launch, the app
  /// coming back to the front and the connection coming back each sync.
  Future<void> sync() async {
    final s = _s;
    if (s == null) return;
    if (_loading) {
      _behind = true;
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = await kept(s.config, 'inbox synced', () => s.config.local.synced(s.uid, _syncedKey), 0);
    if (last > 0 && now - last > _removedKept.inMilliseconds) {
      await _restart(s);
    } else if (_kept(s).isNotEmpty && !await _changes(s)) {
      return;
    }
    await quietly(s.config, 'inbox synced', () => s.config.local.saveSynced(s.uid, _syncedKey, now));
    final forgot = await kept(s.config, 'inbox forgot', () => s.config.local.synced(s.uid, _forgotKey), 0);
    if (now - forgot > _forgetEvery.inMilliseconds) {
      final done = await guard<void>(s.config, 'inbox forget removed', () => s.config.remote.inboxForgetRemoved(s.uid, before: DateTime.now().subtract(_removedKept)));
      if (done.ok) await quietly(s.config, 'inbox forgot', () => s.config.local.saveSynced(s.uid, _forgotKey, now));
    }
    if (_wanted && identical(_s, s)) await more();
  }

  /// What failed or had to wait, once the server is heard again: the changes first, then the page.
  Future<void> _resume() async {
    if (_loading) return;
    if (_behind) await sync();
    if (_wanted && !_behind) await more();
  }

  /// Every kept row let go but the live page's: what changed while the phone was away can't all be known.
  Future<void> _restart(ChatSession s) async {
    _kept(s).removeWhere((id, _) => !_live.contains(id));
    _reached = 0;
    await _done(s, false);
    await _save(s);
    await _show();
  }

  /// The rows changed since [_reached], and the chats removed since (dropped), read once; false when it couldn't finish
  /// ([_behind] until it does).
  Future<bool> _changes(ChatSession s) async {
    _loading = true;
    _behind = true;
    try {
      final first = _reached == 0;
      final since = first ? DateTime.fromMillisecondsSinceEpoch(0) : DateTime.fromMillisecondsSinceEpoch(_reached).subtract(_overlap);
      // Every row is read the first time, but only the marks since the newest row: the older ones were dropped by then.
      final goneSince = first ? _newest(s)?.subtract(_overlap) ?? since : since;
      var reached = _reached;
      String? after;
      while (identical(_s, s)) {
        final got = await guard<ChatPage<InboxEntry>>(
          s.config,
          'inbox sync',
          () => s.config.remote.inboxChanged(s.uid, since: since, after: after, limit: _changesPage),
        );
        if (got case ChatFailed()) return false;
        final page = (got as ChatOk<ChatPage<InboxEntry>>).value;
        _merge(s, page.items);
        for (final r in page.items) {
          reached = max(reached, r.updated?.millisecondsSinceEpoch ?? 0);
        }
        if (page.last) break;
        after = page.next;
      }
      final removed = await guard<List<String>>(s.config, 'inbox removed', () => s.config.remote.inboxRemoved(s.uid, since: goneSince, limit: _changesPage));
      if (removed case ChatFailed()) return false;
      if (!identical(_s, s)) return false;
      await _drop(s, (removed as ChatOk<List<String>>).value);
      if (!identical(_s, s)) return false;
      _reached = reached;
      _behind = false;
      await _save(s);
      await _show();
      return identical(_s, s);
    } finally {
      _loading = false;
    }
  }

  DateTime? _newest(ChatSession s) => _kept(s).values.map((r) => r.updated).nonNulls.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  /// The next older page, after the oldest row kept, read once; false when there are no more, or while one is on the
  /// way (this one then follows it). A page with nothing new (its rows left out by the server, or pinned and so kept already) is read past.
  Future<bool> more() async {
    final s = _s;
    if (s == null || _full || _olderDone) return _wanted = false;
    // Until its page has come: one that failed, or had to wait, is asked again ([_resume]).
    _wanted = true;
    if (_loading) return false;
    _loading = true;
    try {
      final oldest = _oldest(s);
      var after = oldest == null ? null : s.config.remote.inboxAfter(oldest);
      var added = false, last = false;
      while (!added && !last) {
        final page = await _page(s, after);
        if (page == null) return false;
        added = _merge(s, page.items, paged: true);
        last = page.last;
        after = page.next;
      }
      _wanted = false;
      await _done(s, last);
      await _save(s);
      await _show();
      return added;
    } finally {
      _loading = false;
      if (_behind && !_wanted && identical(_s, s)) unawaited(sync());
    }
  }

  /// A pull to refresh: the newest page listened to again, and only the rows changed or removed since [_reached].
  Future<void> refresh() async {
    _listen();
    final s = _s;
    if (s != null && _kept(s).isNotEmpty && !_full && !_loading) await _changes(s);
    await _show();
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

  /// [rows] merged in; true when one wasn't there yet. A row kept that is newer (heard live since) stays. A changed row
  /// older than the read range isn't kept: its page brings it ([paged]).
  bool _merge(ChatSession s, List<InboxEntry> rows, {bool paged = false}) {
    final kept = _kept(s), oldest = paged || _olderDone ? null : _oldest(s);
    var added = false;
    for (final r in rows) {
      final had = kept[r.threadId];
      if (had == null && oldest != null && _older(r, oldest)) continue;
      if (had == null) added = true;
      final newer = had == null || r.seq > had.seq || (r.updated != null && (had.updated == null || r.updated!.isAfter(had.updated!)));
      if (!newer || had == r) continue;
      kept[r.threadId] = r;
      onRow?.call(r);
    }
    return added;
  }

  /// The rows, with how far they reach: always both, as a background engine keeps its own in the same store, and rows
  /// of one with the reach of the other would hide a gap.
  Future<void> _save(ChatSession s) async {
    final reached = _reached;
    await quietly(s.config, 'inbox save', () => s.config.local.saveInbox(s.uid, [..._kept(s).values]));
    await quietly(s.config, 'inbox reached', () => s.config.local.saveSynced(s.uid, _reachedKey, reached));
  }
}
