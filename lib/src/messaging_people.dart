part of 'messaging.dart';

/// [Messaging]'s blocks, reports, search and wiping an account's chats.
mixin _MessagingPeople {
  ChatSession? get _session;
  MessagingConfig get _config;
  Inbox get _inbox;
  abstract Outbox? _outbox;
  void _follow(Outbox outbox);
  Future<void> logout();

  /// [userId] blocked; the user's thread with them ends.
  Future<ChatResult<void>> block(String userId) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (!ChatIds.valid(userId) || userId == s.uid) return const ChatFailed(ChatFailure.invalid);
    final done = await guard<void>(_config, 'block', () => _config.blocks.block(s.uid, userId));
    if (!done.ok) return done;
    final rows = _inbox.chats.value.where((r) => r.kind == ChatKind.thread && r.partner == userId);
    for (final row in [...rows]) {
      await guard<void>(_config, 'block close', () => _config.remoteOf(row.threadId).close(row.threadId, s.uid));
    }
    s.emit(const ChatEvent(ChatEventKind.blocked));
    await _inbox.refresh();
    return done;
  }

  /// [userId] unblocked; a chat that ended stays ended.
  Future<ChatResult<void>> unblock(String userId) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final done = await guard<void>(_config, 'unblock', () => _config.blocks.unblock(s.uid, userId));
    if (done.ok) {
      s.emit(const ChatEvent(ChatEventKind.unblocked));
      await _inbox.refresh();
    }
    return done;
  }

  /// The people the user blocked, the newest first, [ChatLimits.blocks] at a time.
  Future<ChatResult<ChatPage<String>>> blocks({String? after}) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    return guard(_config, 'blocks', () => _config.blocks.blocks(s.uid, after: after, limit: _config.limits.blocks));
  }

  /// Each of [reports] sent, in order; one result for each (one failing doesn't stop the others).
  Future<List<ChatResult<void>>> report(List<ChatReportBase> reports) async {
    final s = _session;
    if (s == null) return [for (final _ in reports) const ChatFailed<void>(ChatFailure.signedOut)];
    final limits = _config.limits;
    return [
      for (final r in reports)
        if (!ChatIds.valid(r.threadId) || r.reasons.isEmpty || r.reasons.length > limits.reasons || r.note.length > limits.note)
          const ChatFailed<void>(ChatFailure.invalid)
        else
          await guard<void>(_config, 'report', () async {
            final sent = await _config.reports.send(s.uid, r);
            if (sent.ok) s.emit(ChatEvent(ChatEventKind.reported, threadId: r.threadId));
            return sent;
          }),
    ];
  }

  /// The messages whose words hold [text], newest first (in [threadId] only when given): this phone's (what it hasn't
  /// kept isn't found), or the server's when [server] (unsupported where it can't search).
  Future<ChatResult<List<Message>>> search(String text, {String? threadId, bool server = false}) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (text.trim().isEmpty || text.length > _config.limits.text) return const ChatFailed(ChatFailure.invalid);
    final limit = _config.limits.found;
    if (server) {
      final remote = threadId == null ? _config.remote : _config.remoteOf(threadId);
      final found = await guard<List<Message>>(_config, 'search', () => remote.search(s.uid, text, threadId: threadId, limit: limit));
      final now = DateTime.now();
      if (found case ChatOk(:final value)) {
        return ChatOk([for (final m in value) if (!_cleared(m)) if (await s.receive(m) case final open? when open.searchable(now)) open]);
      }
      return found;
    }
    return guard(_config, 'search', () async {
      final now = DateTime.now();
      return ChatOk([for (final m in await _config.local.search(s.uid, text, threadId: threadId, limit: limit)) if (m.searchable(now) && !_cleared(m)) m]);
    });
  }

  /// [m] is in what the user deleted of its chat for themselves.
  bool _cleared(Message m) => m.seq > 0 && m.seq <= (_inbox.row(m.threadId)?.clearedSeq ?? 0);

  /// Every chat of the user gone (their account is going): the server's, the files, and this phone's copy.
  Future<ChatResult<void>> wipe() async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final threads = [for (final r in _inbox.chats.value) r.threadId];
    _outbox?.close();
    for (final id in threads) {
      await quietly(_config, 'wipe files', () => _config.files.wipe(id));
    }
    final done = await guard<void>(_config, 'wipe', () => _config.remote.wipe(s.uid));
    if (!done.ok) {
      // Not gone: what waited goes on.
      final outbox = _outbox = Outbox(s);
      _follow(outbox);
      await outbox.start();
      return done;
    }
    await quietly(_config, 'wipe local', () => _config.local.clear(s.uid));
    await logout();
    return done;
  }
}
