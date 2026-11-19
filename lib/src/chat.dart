import 'dart:async';

import 'package:flutter/foundation.dart';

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

/// One chat, made by [Messaging]'s open or start: its messages (what this phone kept at once, then only what it
/// hasn't got, by seq, then each new one alone), sending, its members, and leaving or ending it.
class Chat {
  Chat(this._s, this._outbox, ChatThread thread, {required this.onReport}) : _info = ValueNotifier(thread) {
    _live = ChatLive(_s, thread.id, () => _remote);
  }

  late final ChatLive _live;

  final ChatSession _s;
  final Outbox _outbox;
  final ValueNotifier<ChatThread> _info;
  final _messages = ValueNotifier<List<Message>>(const []);
  final _seen = ValueNotifier<int>(0);

  /// Sends reports through [Messaging.report].
  final Future<List<ChatResult<void>>> Function(List<ChatReportBase> reports) onReport;

  /// Whether the user muted this chat (Messaging asks the inbox).
  bool Function() muted = () => false;

  String get id => _info.value.id;

  /// The chat: its kind, members, owner, title, and whether it is closed.
  ValueListenable<ChatThread> get info => _info;

  /// Its messages, oldest first: the kept ones, then the user's still going (sending) or refused (failed).
  ValueListenable<List<Message>> get messages => _messages;

  /// How far the others have seen the user's messages (a seq).
  ValueListenable<int> get seen => _seen;

  /// Every member's receipt: how far the chat is on their phone (delivered) and how far they looked (seen).
  ValueListenable<Map<String, ChatReceipt>> get receipts => _live.receipts;

  /// Who else is typing now.
  ValueListenable<Set<String>> get typing => _live.typing;

  /// The replies to [root] (its reply thread), oldest first.
  List<Message> replies(String root) => [for (final m in _messages.value) if (m.root == root) m];

  /// The user is typing: the others see it until a few seconds after the last key.
  void type() => _live.typed();

  /// How far each of the user's messages' files are, 0 to 1, by message id.
  ValueListenable<Map<String, double>> get uploads => _outbox.progress;

  ChatRemote get _remote => _s.config.remoteOf(id);

  final _kept = <String, Message>{};
  int _synced = 0;
  int _readTo = 0;
  int _rowSeq = 0;
  bool _older = true;
  bool _top = false;
  StreamSubscription<Message>? _watch;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _again;

  /// Shows what this phone kept, then catches up and listens (Messaging calls it when the chat is opened).
  Future<void> resume(InboxEntry? row) async {
    if (row != null) follow(row);
    final local = _s.config.local;
    _synced = await local.synced(_s.uid, id);
    _keep(await local.messages(_s.uid, id, limit: _s.config.limits.page));
    _outbox.items.addListener(_show);
    _subs.add(_outbox.sent.listen((m) {
      if (m.threadId != id) return;
      // The user's own, open already: shown at once (never missing between the outbox and the chat), kept after.
      _keep([m]);
      _show();
      unawaited(_heard([m]));
    }));
    _show();
    _live.start();
    unawaited(_catchUp().then((_) => _listen()));
  }

  /// Off the stack: stops listening; what it holds stays for the next open.
  void pause() {
    _top = false;
    _live.stop();
    _again?.cancel();
    unawaited(_watch?.cancel());
    _watch = null;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _outbox.items.removeListener(_show);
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
    if (row.closed && !_info.value.closed) _info.value = _info.value.copyWith(closed: true);
    // Open, and the server has more than it heard (one came between catching up and listening): fetch it.
    if (ahead && _watch != null) unawaited(_catchUp());
  }

  /// Only what is missing, after [_synced], a page at a time; nothing read when the row says nothing is new. Asked
  /// again while it runs, it gives the same run.
  Future<void> _catchUp() => _sync ??= _fetch().whenComplete(() => _sync = null);
  Future<void>? _sync;

  Future<void> _fetch() async {
    while (_rowSeq == 0 || _rowSeq > _synced) {
      final page = await guard<ChatPage<Message>>(_s.config, 'chat since', () => _remote.since(id, _synced, limit: _s.config.limits.page));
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
        if (m.seq <= _synced + 1) return unawaited(_heard([m]));
        // Some were missed: fetch what lies between.
        if (m.seq > _rowSeq) _rowSeq = m.seq;
        unawaited(_catchUp());
      },
      onError: (Object e, StackTrace st) {
        tell(_s.config, e, st, 'chat watch');
        _again?.cancel();
        _again = Timer(const Duration(seconds: 5), () => unawaited(_catchUp().then((_) => _listen())));
      },
    );
  }

  Future<void> _heard(List<Message> messages) async {
    final fresh = [for (final m in messages) ?await _s.receive(m)];
    _keep(fresh);
    final last = messages.fold(_synced, (seq, m) => m.seq == seq + 1 ? m.seq : seq);
    await quietly(_s.config, 'chat keep', () async {
      await _s.config.local.saveMessages(_s.uid, id, fresh);
      if (last > _synced) await _s.config.local.saveSynced(_s.uid, id, last);
    });
    _synced = last > _synced ? last : _synced;
    _show();
    if (fresh.any((m) => m.from != _s.uid)) _live.delivered(_synced);
    for (final m in fresh.where((m) => m.from != _s.uid && !m.content.silent)) {
      _s.emit(ChatEvent(ChatEventKind.received, threadId: id, messageId: m.id));
      if (!_top) unawaited(quietly(_s.config, 'chat notify', () => _s.config.notifier.received(m, null, muted: muted())));
    }
    if (_top) await _markRead();
  }

  void _keep(List<Message> messages) {
    for (final m in messages) {
      _kept[m.id] = m;
    }
  }

  void _show() => _messages.value = fold([
    ..._kept.values,
    for (final item in _outbox.items.value)
      if (item.message.threadId == id && !_kept.containsKey(item.id)) item.message,
  ]);

  Future<void> _markRead() async {
    final last = _synced;
    if (last <= _readTo) return;
    _readTo = last;
    final done = await guard<void>(_s.config, 'chat read', () => _remote.read(_s.uid, id, last, receipts: _s.receipts(id)));
    if (done.ok) _s.emit(ChatEvent(ChatEventKind.read, threadId: id));
  }

  /// Older messages, this phone's first; false when there are none left.
  Future<bool> more() async {
    final oldest = _kept.values.where((m) => m.seq > 0).fold<int?>(null, (a, m) => a == null || m.seq < a ? m.seq : a);
    if (oldest == null || oldest <= 1) return false;
    final local = await _s.config.local.messages(_s.uid, id, before: oldest, limit: _s.config.limits.page);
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

  /// [content] sent (quoting [replyTo], in [root]'s reply thread): shown at once as sending, then as the outbox gets on.
  Future<SendResult> send(MessageContent content, {String? replyTo, String? root}) async {
    final thread = _info.value;
    if (thread.closed) return const SendInvalid(ChatFailure.closed);
    if (!thread.members.contains(_s.uid)) return const SendInvalid(ChatFailure.refused);
    if (!content.fits(_s.config.limits) || (replyTo != null && !ChatIds.valid(replyTo)) || (root != null && !ChatIds.valid(root))) {
      return const SendInvalid(ChatFailure.invalid);
    }
    final checked = await _s.beforeSend(id, content);
    if (checked == null || !checked.fits(_s.config.limits)) return const SendInvalid(ChatFailure.invalid);
    // Its files copied where they stay until they go (the picker's or recorder's copy may not).
    final kept = <ChatFile>[];
    for (final f in checked.files) {
      final local = f.local;
      kept.add(local == null ? f : ChatFile(local: await _s.config.local.keepFile(_s.uid, local), remote: f.remote, size: f.size, type: f.type));
    }
    final message = Message(
      id: ChatIds.next(),
      threadId: id,
      from: _s.uid,
      at: DateTime.now(),
      content: kept.isEmpty ? checked : checked.withFiles(kept),
      replyTo: replyTo,
      root: root,
      status: MessageStatus.sending,
    );
    return _outbox.add(OutboxItem(message: message, members: thread.members));
  }

  /// The user's own [messageId] now says [content] (not one unsent).
  Future<SendResult> edit(String messageId, MessageContent content) {
    final m = _shown(messageId);
    if (m == null || m.from != _s.uid || m.unsent) return Future.value(const SendInvalid(ChatFailure.refused));
    return send(EditMessage(messageId, content));
  }

  /// The user's own [messageId] taken back: everyone sees it was unsent.
  Future<SendResult> unsend(String messageId) {
    final m = _shown(messageId);
    if (m == null || m.from != _s.uid || m.unsent) return Future.value(const SendInvalid(ChatFailure.refused));
    return send(UnsendMessage(messageId));
  }

  /// The user's [emoji] put on [messageId], or taken off it.
  Future<SendResult> react(String messageId, String emoji) => _react(messageId, emoji, true);
  Future<SendResult> unreact(String messageId, String emoji) => _react(messageId, emoji, false);

  Future<SendResult> _react(String messageId, String emoji, bool add) {
    final m = _shown(messageId);
    if (m == null || m.unsent || (m.reactions[emoji]?.contains(_s.uid) ?? false) == add) return Future.value(const SendInvalid(ChatFailure.invalid));
    return send(ReactionMessage(messageId, emoji, add: add));
  }

  Message? _shown(String messageId) => _messages.value.where((m) => m.id == messageId).firstOrNull;

  /// A failed message sent again, with the same id.
  Future<SendResult> retry(String messageId) => _outbox.retry(messageId);

  /// A message still going (or failed) dropped, its uploads stopped.
  Future<void> cancel(String messageId) => _outbox.cancel(messageId);

  /// Its members, [ChatLimits.members] at a time.
  Future<ChatResult<ChatPage<ChatMember>>> members({String? after}) =>
      guard(_s.config, 'chat members', () => _remote.members(id, after: after, limit: _s.config.limits.members));

  /// [ids] added to the group (by its owner or an admin).
  Future<ChatResult<void>> add(List<String> ids) async {
    if (ids.isEmpty || ids.any((i) => !ChatIds.valid(i))) return const ChatFailed(ChatFailure.invalid);
    final done = await guard<void>(_s.config, 'chat add', () => _remote.add(id, _s.uid, ids));
    if (done.ok) _info.value = _info.value.copyWith(members: ({..._info.value.members, ...ids}.toList()..sort()));
    return done;
  }

  /// [member] taken out of the group (by its owner or an admin).
  Future<ChatResult<void>> kick(String member) async {
    final done = await guard<void>(_s.config, 'chat kick', () => _remote.remove(id, _s.uid, member));
    if (done.ok) _info.value = _info.value.copyWith(members: [..._info.value.members.where((m) => m != member)]);
    return done;
  }

  /// The user leaves: a thread ends; a group ends when they own it or are its last member.
  Future<ChatResult<void>> leave() async {
    final thread = _info.value;
    final last = thread.owner == _s.uid || thread.members.length <= 1;
    if (thread.kind == ChatKind.thread || last) {
      final ended = await end();
      if (thread.kind == ChatKind.thread || !ended.ok) return ended;
    }
    final done = await guard<void>(_s.config, 'chat leave', () => _remote.remove(id, _s.uid, _s.uid));
    if (done.ok) {
      // Not in it any more: nothing of it stays on this phone.
      await quietly(_s.config, 'chat forget', () => _s.config.local.forget(_s.uid, id));
      _s.emit(ChatEvent(ChatEventKind.left, threadId: id));
    }
    return done;
  }

  /// Closed for everyone: nobody can write in it again.
  Future<ChatResult<void>> end() async {
    final done = await guard<void>(_s.config, 'chat end', () => _remote.close(id, _s.uid));
    if (done.ok) {
      _info.value = _info.value.copyWith(closed: true);
      _s.emit(ChatEvent(ChatEventKind.ended, threadId: id));
    }
    return done;
  }

  /// This chat reported, or one of its messages when [message] is given.
  Future<ChatResult<void>> report(List<String> reasons, {String? message, String note = ''}) async {
    final report = message == null
        ? ChatReport(threadId: id, reasons: reasons, note: note)
        : MessageReport(threadId: id, messageId: message, reasons: reasons, note: note);
    return (await onReport([report])).single;
  }
}
