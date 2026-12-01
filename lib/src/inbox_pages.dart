part of 'inbox.dart';

/// [Inbox]'s older pages: read once each, never heard live (only the newest page is), so a long inbox keeps one
/// listener of one page however far it is scrolled.
mixin _InboxPages {
  ChatSession? get _s;
  Map<ChatRemote, Map<String, InboxEntry>> get _rows;
  int get _window;
  bool get _full;
  abstract String? _next;
  abstract bool _olderDone;
  abstract int _pages;
  abstract bool _loading;
  Set<String> get _live;
  void Function(InboxEntry row)? get onRow;
  void _listen();
  Future<void> _show();

  /// The next older page of the app server's rows, read once; false when there are no more, or while one is on the
  /// way. The first read starts from the newest (a page the live one already has), so it goes on to the next.
  Future<bool> more() async {
    final s = _s;
    if (s == null || _full || _olderDone || _loading) return false;
    _loading = true;
    try {
      var added = false;
      while (!added && !_olderDone && identical(_s, s)) {
        final page = await guard<ChatPage<InboxEntry>>(
          s.config,
          'inbox more',
          () => s.config.remote.inbox(s.uid, after: _next, limit: _window),
        );
        if (page case ChatFailed()) return false;
        final value = (page as ChatOk<ChatPage<InboxEntry>>).value;
        if (!identical(_s, s)) return false;
        added = _older(s, value.items, fresh: false);
        _next = value.next;
        _olderDone = value.next == null;
        _pages++;
      }
      await _show();
      return added;
    } finally {
      _loading = false;
    }
  }

  /// Everything heard again (after being offline, or a pull to refresh): the newest page listened to again, and the
  /// older pages read so far read again, so their rows are fresh and a row taken away meanwhile goes.
  Future<void> refresh() async {
    _listen();
    final s = _s;
    final pages = _pages;
    if (s != null && pages > 0 && !_loading) {
      _loading = true;
      try {
        String? after;
        final heard = <String>{};
        DateTime? oldest;
        var done = false;
        for (var n = 0; n < pages && !done; n++) {
          final page = await guard<ChatPage<InboxEntry>>(s.config, 'inbox refresh', () => s.config.remote.inbox(s.uid, after: after, limit: _window));
          if (page case ChatFailed()) break;
          final value = (page as ChatOk<ChatPage<InboxEntry>>).value;
          if (!identical(_s, s)) return;
          _older(s, value.items, fresh: true);
          heard.addAll(value.items.map((r) => r.threadId));
          for (final r in value.items) {
            if (oldest == null || r.at.isBefore(oldest)) oldest = r.at;
          }
          after = value.next;
          done = value.next == null;
        }
        // A row read before, inside the range read again, and not there now: taken away (left, taken out, wiped).
        final rows = _rows[s.config.remote];
        if (rows != null && oldest != null) {
          rows.removeWhere((id, r) => !heard.contains(id) && (done || !r.at.isBefore(oldest!)) && !_live.contains(id));
        }
        _next = after;
        _olderDone = done;
      } finally {
        _loading = false;
      }
    }
    await _show();
  }

  /// [rows] of an older page merged in; true when one wasn't there yet. [fresh]: they replace what was kept; else a
  /// row heard live since (a higher seq) stays as it is.
  bool _older(ChatSession s, List<InboxEntry> rows, {required bool fresh}) {
    final kept = _rows.putIfAbsent(s.config.remote, () => {});
    var added = false;
    for (final r in rows) {
      final had = kept[r.threadId];
      if (had == null) added = true;
      if (had == null || fresh || r.seq > had.seq) {
        kept[r.threadId] = r;
        if (!identical(had, r)) onRow?.call(r);
      }
    }
    return added;
  }
}
