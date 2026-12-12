import 'dart:async';

import 'package:flutter/foundation.dart';

import 'core/backoff.dart';
import 'core/chat_live.dart';
import 'core/fold.dart';
import 'core/guard.dart';
import 'core/outbox.dart';
import 'core/session.dart';
import 'delegates/chat_remote.dart';
import 'ids.dart';
import 'models/chat_event.dart';
import 'models/chat_failure.dart';
import 'models/chat_file.dart';
import 'models/chat_live.dart';
import 'models/chat_member.dart';
import 'models/chat_page.dart';
import 'models/chat_report.dart';
import 'models/chat_result.dart';
import 'models/chat_thread.dart';
import 'models/inbox_entry.dart';
import 'models/message.dart';
import 'models/message_content.dart';
import 'models/outbox_item.dart';
import 'models/send_result.dart';

part 'chat_actions.dart';
part 'chat_members.dart';

/// One chat, made by [Messaging]'s open or start: its messages (what this phone kept at once, then only what it
/// hasn't got, by seq, then each new one alone), sending, its members, and leaving or ending it.
class Chat with _ChatMembers, _ChatActions {
  /// Made by [Messaging] only: the app makes chats active with [Messaging.activate] or [Messaging.start].
  Chat(this._s, this._outbox, ChatThread thread, {required this.onReport, required this.onFind}) : _info = ValueNotifier(thread) {
    _live = ChatLive(_s, thread.id, () => _remote);
  }

  late final ChatLive _live;

  @override
  final ChatSession _s;
  final Outbox _outbox;
  @override
  final ValueNotifier<ChatThread> _info;
  @override
  final _messages = ValueNotifier<List<Message>>(const []);
  final _seen = ValueNotifier<int>(0);

  /// Sends reports through [Messaging.report].
  @override
  final Future<List<ChatResult<void>>> Function(List<ChatReportBase> reports) onReport;

  /// Another of the user's chats, for a forward (Messaging finds it without opening it).
  @override
  final Future<ChatResult<Chat>> Function(String threadId) onFind;

  /// Whether the user muted this chat (Messaging asks the inbox).
  bool Function() muted = () => false;

  @override
  String get id => _info.value.id;

  /// The chat: its kind, members, owner, title, and whether it is closed.
  ValueListenable<ChatThread> get info => _info;

  /// Its messages, oldest first: the kept ones, then the user's still going (sending) or refused (failed).
  ValueListenable<List<Message>> get messages => _messages;

  /// How far the others have seen the user's messages (a seq).
  ValueListenable<int> get seen => _seen;

  /// Every member's receipt: how far the chat is on their phone (delivered) and how far they looked (seen).
  ValueListenable<Map<String, ChatReceipt>> get receipts => _live.receipts;

  /// How far each of the user's messages' files are, 0 to 1, by message id.
  ValueListenable<Map<String, double>> get uploads => _outbox.progress;

  @override
  ChatRemote get _remote => _s.config.remoteOf(id);

  @override
  final _kept = <String, Message>{};
  int _synced = 0;
  int _readTo = 0;
  int _rowSeq = 0;

  /// The user deleted the chat for themselves up to here (a seq): nothing up to it is fetched, kept or shown.
  int _cleared = 0;
  bool _older = true;
  bool _top = false;

  /// What the last [_show] was made from and gave: the same again folds and shows nothing new.
  List<Message> _mine = const [], _raw = const [], _folded = const [];
  StreamSubscription<Message>? _watch;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _again;
  final _backoff = Backoff();

  /// Shows what this phone kept, then catches up and listens (Messaging calls it when the chat is opened).
  Future<void> resume(InboxEntry? row) async {
    if (row != null) follow(row);
    final local = _s.config.local;
    _synced = await kept(_s.config, 'chat synced', () => local.synced(_s.uid, id), 0);
    // Nothing kept (a new phone): only the newest page is caught up; older ones come with more().
    if (_synced == 0 && _rowSeq > _s.config.limits.page) _synced = _rowSeq - _s.config.limits.page;
    if (_synced < _cleared) _synced = _cleared;
    _keep(await kept(_s.config, 'chat kept', () => local.messages(_s.uid, id, limit: _s.config.limits.page), const <Message>[]));
    _outbox.items.addListener(_outboxChanged);
    _subs.add(_outbox.sent.listen((m) {
      if (m.threadId != id) return;
      // The user's own, open already: shown at once (never missing between the outbox and the chat), kept after.
      _keep([m]);
      _show();
      unawaited(_heard([m]));
    }));
    _show();
    if (_s.config.receipts) _live.start();
    unawaited(_catchUp().then((_) => _listen()));
  }

  /// What is missing kept on this phone with nothing shown, told or marked read, so search finds it: the newest page
  /// when nothing is kept, else what came after it; not listened to after. Nothing is read when nothing is new.
  Future<void> prefetch(InboxEntry row) async {
    follow(row);
    _synced = await kept(_s.config, 'chat synced', () => _s.config.local.synced(_s.uid, id), 0);
    if (_synced == 0 && _rowSeq > _s.config.limits.page) _synced = _rowSeq - _s.config.limits.page;
    if (_synced < _cleared) _synced = _cleared;
    if (_rowSeq <= _synced) return;
    _quiet = true;
    try {
      await _catchUp();
    } finally {
      _quiet = false;
    }
  }

  /// Fetching for [prefetch]: what comes in is kept, not told (no notification, no received event).
  bool _quiet = false;

  /// Off the stack: stops listening; what it holds stays for the next open.
  void pause() {
    _top = false;
    _live.stop();
    _again?.cancel();
    _backoff.reset();
    _expiry?.cancel();
    unawaited(_watch?.cancel());
    _watch = null;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _outbox.items.removeListener(_outboxChanged);
  }

  /// Whether the user sees this chat now: only then it marks what they read.
  set top(bool value) {
    _top = value;
    if (value) unawaited(_markRead());
  }

  /// Its inbox row changed: the server has messages up to [InboxEntry.seq], and the others saw up to seenSeq.
  void follow(InboxEntry row) {
    _seen.value = row.seenSeq;
    final ahead = row.seq > _synced;
    _rowSeq = row.seq;
    if (row.clearedSeq > _cleared) _clear(row.clearedSeq);
    if (row.closed && !_info.value.closed) _info.value = _info.value.copyWith(closed: true);
    // Open, and the server has more than it heard (one came between catching up and listening): fetch it.
    if (ahead && _watch != null) unawaited(_catchUp());
  }

  /// Deleted for the user up to [seq]: what was kept up to it goes, here and on this phone.
  void _clear(int seq) {
    _cleared = seq;
    if (_synced < seq) _synced = seq;
    final gone = [for (final m in _kept.values) if (m.seq > 0 && m.seq <= seq) m.id];
    for (final m in gone) {
      _kept.remove(m);
    }
    if (gone.isNotEmpty) unawaited(quietly(_s.config, 'chat clear', () => _s.config.local.removeMessages(_s.uid, id, gone)));
    _show();
  }

  /// Only what is missing, after [_synced], a page at a time; nothing read when the row says nothing is new. Asked
  /// again while it runs, it gives the same run.
  Future<void> _catchUp() => _sync ??= _fetch().whenComplete(() => _sync = null);
  Future<void>? _sync;

  Future<void> _fetch() async {
    final limit = _s.config.limits.page;
    // Far behind: the newest page first, so the bottom of the chat shows at once; what lies between comes after.
    if (_synced > 0 && _rowSeq - _synced > limit) {
      final tail = await guard<ChatPage<Message>>(_s.config, 'chat since', () => _remote.since(id, _rowSeq - limit, limit: limit, last: _rowSeq));
      if (tail case ChatOk(:final value)) await _heard(value.items);
    }
    while (_rowSeq == 0 || _rowSeq > _synced) {
      final page = await guard<ChatPage<Message>>(_s.config, 'chat since', () => _remote.since(id, _synced, limit: limit, last: _rowSeq > 0 ? _rowSeq : null));
      if (page case ChatOk(:final value)) {
        if (value.items.isEmpty) break;
        await _heard(value.items);
        if (value.last) break;
      } else {
        break;
      }
    }
  }

  /// Everything up to [seq] fetched and kept (a push said it is there).
  Future<void> reach(int seq) async {
    if (seq > _rowSeq) _rowSeq = seq;
    await _catchUp();
    if (_synced < seq) await _catchUp();
  }

  void _listen() {
    unawaited(_watch?.cancel());
    _watch = _remote.watch(id, after: _synced).listen(
      (m) {
        _backoff.reset();
        if (m.seq <= _synced + 1) return unawaited(_heard([m]));
        // Some were missed: fetch what lies between.
        if (m.seq > _rowSeq) _rowSeq = m.seq;
        unawaited(_catchUp());
      },
      onError: (Object e, StackTrace st) {
        tell(_s.config, e, st, 'chat watch');
        _again?.cancel();
        _again = Timer(_backoff.next(), () => unawaited(_catchUp().then((_) => _listen())));
      },
    );
  }

  Future<void> _heard(List<Message> messages) async {
    final fresh = [for (final m in messages) ?await _s.receive(m)];
    // Heard before (the newest page first, then what lay between): told only once.
    final told = {for (final m in fresh) if (_kept.containsKey(m.id)) m.id};
    _keep(fresh);
    var last = messages.fold(_synced, (seq, m) => m.seq == seq + 1 ? m.seq : seq);
    // What it had already right after them (the newest page, fetched first) counts too, so it isn't fetched again.
    final kept = {for (final m in _kept.values) m.seq};
    while (kept.contains(last + 1)) {
      last++;
    }
    await quietly(_s.config, 'chat keep', () async {
      await _s.config.local.saveMessages(_s.uid, id, settled(fresh, _kept.values));
      if (last > _synced) await _s.config.local.saveSynced(_s.uid, id, last);
    });
    _synced = last > _synced ? last : _synced;
    _show();
    if (_s.config.receipts && fresh.any((m) => m.from != _s.uid)) _live.delivered(_synced);
    for (final m in fresh.where((m) => !_quiet && m.from != _s.uid && !m.content.silent && !told.contains(m.id))) {
      _s.emit(ChatEvent(ChatEventKind.received, threadId: id, messageId: m.id));
      if (!_top) unawaited(quietly(_s.config, 'chat notify', () => _s.config.notifier.received(m, null, muted: muted())));
    }
    if (_top) await _markRead();
  }

  void _keep(List<Message> messages) {
    for (final m in messages) {
      if (m.seq == 0 || m.seq > _cleared) _kept[m.id] = m;
    }
    // The server's own (with a seq): a failed copy of one still in the outbox went after all.
    unawaited(_outbox.landed([for (final m in messages) if (m.seq > 0) m.id]));
  }

  /// This chat's messages in the outbox, as it holds them now.
  List<Message> _ownOutbox() => [for (final item in _outbox.items.value) if (item.message.threadId == id) item.message];

  /// The outbox changed: shown again only when this chat's part of it did (another chat's send changes nothing here).
  void _outboxChanged() {
    if (!_same(_ownOutbox(), _mine)) _show();
  }

  @override
  void _show() {
    final now = DateTime.now();
    final mine = _mine = _ownOutbox();
    final raw = [..._kept.values, for (final m in mine) if (!_kept.containsKey(m.id)) m];
    // Made from the very same messages: the same fold.
    final all = _same(raw, _raw) ? _folded : fold(raw);
    _raw = raw;
    _folded = all;
    final shown = [for (final m in all) if (!m.expired(now)) m];
    // The very same messages: listeners would only redraw what they show already.
    if (!_same(shown, _messages.value)) _messages.value = shown;
    _expire(all, now);
  }

  /// The same messages (the same objects), in the same order.
  static bool _same(List<Message> a, List<Message> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  Future<void> _markRead() async {
    final last = _synced;
    if (!_s.config.receipts || last <= _readTo) return;
    _readTo = last;
    final done = await guard<void>(_s.config, 'chat read', () => _remote.read(_s.uid, id, last, receipts: _s.receipts(id)));
    if (done.ok) _s.emit(ChatEvent(ChatEventKind.read, threadId: id));
  }

  /// Older messages, this phone's first; false when there are none left.
  Future<bool> more() async {
    final oldest = _kept.values.where((m) => m.seq > 0).fold<int?>(null, (a, m) => a == null || m.seq < a ? m.seq : a);
    if (oldest == null || oldest <= _cleared + 1) return false;
    final local = await kept(_s.config, 'chat kept', () => _s.config.local.messages(_s.uid, id, before: oldest, limit: _s.config.limits.page), const <Message>[]);
    if (local.isNotEmpty) {
      _keep(local);
      _show();
      return true;
    }
    if (!_older) return false;
    final page = await guard<ChatPage<Message>>(_s.config, 'chat before', () => _remote.before(id, oldest, limit: _s.config.limits.page));
    if (page case ChatOk(:final value)) {
      final fresh = [for (final m in value.items) ?await _s.receive(m)];
      _keep(fresh);
      await quietly(_s.config, 'chat keep', () => _s.config.local.saveMessages(_s.uid, id, fresh));
      _older = !value.last;
      _show();
      return value.items.isNotEmpty;
    }
    return false;
  }

  /// [content] sent (quoting [replyTo], in [root]'s reply thread; gone for everyone [expires] after it is sent, when
  /// given): shown at once as sending, then as the outbox gets on. [id], when given, is its id, so a message the app
  /// already shows as its own (one held before it went) stays the same one; sent again, it is still one.
  @override
  Future<SendResult> send(MessageContent content, {String? id, String? replyTo, String? root, Duration? expires}) =>
      _post(content, messageId: id, replyTo: replyTo, root: root, expires: expires);

  Future<SendResult> _post(MessageContent content, {String? messageId, String? replyTo, String? root, Duration? expires, bool forwarded = false}) async {
    final thread = _info.value;
    if (thread.closed) return const SendInvalid(ChatFailure.closed);
    if (!thread.members.contains(_s.uid)) return const SendInvalid(ChatFailure.refused);
    if (!content.fits(_s.config.limits) || (expires != null && expires <= Duration.zero) || (messageId != null && !ChatIds.valid(messageId)) || (replyTo != null && !ChatIds.valid(replyTo)) || (root != null && !ChatIds.valid(root))) {
      return const SendInvalid(ChatFailure.invalid);
    }
    final checked = await _s.beforeSend(id, content);
    if (checked == null || !checked.fits(_s.config.limits)) return const SendInvalid(ChatFailure.invalid);
    // Its files copied where they stay until they go (the picker's or recorder's copy may not).
    final copies = <ChatFile>[];
    for (final f in checked.files) {
      final local = f.local;
      copies.add(local == null ? f : f.at(await kept(_s.config, 'chat keep file', () => _s.config.local.keepFile(_s.uid, local), local)));
    }
    final now = DateTime.now();
    final message = Message(
      id: messageId ?? ChatIds.next(),
      threadId: id,
      from: _s.uid,
      at: now,
      forwarded: forwarded,
      expiresAt: expires == null ? null : now.add(expires),
      content: copies.isEmpty ? checked : checked.withFiles(copies),
      replyTo: replyTo,
      root: root,
      status: MessageStatus.sending,
    );
    return _outbox.add(OutboxItem(message: message, members: thread.members));
  }

  /// A failed message sent again, with the same id.
  Future<SendResult> retry(String messageId) => _outbox.retry(messageId);

  /// A message still going (or failed) dropped, its uploads stopped.
  Future<void> cancel(String messageId) => _outbox.cancel(messageId);
}
