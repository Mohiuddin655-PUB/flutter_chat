import 'dart:async';

import 'package:flutter/foundation.dart';

import 'chat.dart';
import 'config.dart';
import 'core/guard.dart';
import 'core/outbox.dart';
import 'core/session.dart';
import 'core/sync.dart';
import 'ids.dart';
import 'inbox.dart';
import 'models/chat_event.dart';
import 'models/chat_failure.dart';
import 'models/chat_live.dart';
import 'models/chat_page.dart';
import 'models/chat_push.dart';
import 'models/chat_report.dart';
import 'models/chat_result.dart';
import 'models/chat_start.dart';
import 'models/chat_thread.dart';
import 'models/message.dart';
import 'models/outbox_item.dart';
import 'models/message_content.dart';

/// The one way in: the app calls [Messaging.init] once (with a ChatUser, the package logs users in and out itself);
/// the inbox and each chat are made by the package.
class Messaging {
  Messaging._();

  static final i = Messaging._();

  MessagingConfig _config = MessagingConfig();
  ChatSession? _session;
  Outbox? _outbox;
  final Inbox _inbox = Inbox();

  /// This phone's push address, as last given ([token]).
  ({String device, String token})? _device;
  final _events = StreamController<ChatEvent>.broadcast();
  final _stack = ValueNotifier<List<Chat>>(const []);

  /// Closed chats kept for their next open, the least used first.
  final _kept = <String, Chat>{};

  MessagingConfig get config => _config;

  /// The signed-in user's id, or null.
  String? get user => _session?.uid;

  /// The signed-in user's inbox (empty when nobody is); the same one across logins.
  Inbox get inbox => _inbox;

  /// The open chats, the one the user sees last.
  ValueListenable<List<Chat>> get stack => _stack;

  /// What waits to go (or failed), oldest first, across every chat: for the app's uploads notification and its
  /// background job.
  ValueListenable<List<OutboxItem>> get waiting => _waiting;
  final _waiting = ValueNotifier<List<OutboxItem>>(const []);

  /// How far each waiting message's files are, 0 to 1, by message id.
  ValueListenable<Map<String, double>> get uploads => _uploads;
  final _uploads = ValueNotifier<Map<String, double>>(const {});

  void _mirror() {
    _waiting.value = _outbox?.items.value ?? const [];
    _uploads.value = _outbox?.progress.value ?? const {};
    // The app's notice: the messages whose files are still going up.
    final up = [for (final i in _waiting.value) if (i.waiting && i.up.length < i.message.content.files.length) i];
    unawaited(quietly(_config, 'uploading', () => _config.notifier.uploading(up, _uploads.value)));
  }

  /// Until nothing waits to go (or [timeout]): a background job's run. True when nothing is left.
  Future<bool> drain({Duration timeout = const Duration(minutes: 8)}) async {
    bool empty() => !_waiting.value.any((i) => i.waiting);
    if (empty()) return true;
    final done = Completer<void>();
    void check() {
      if (empty() && !done.isCompleted) done.complete();
    }
    _waiting.addListener(check);
    await done.future.timeout(timeout, onTimeout: () {});
    _waiting.removeListener(check);
    return empty();
  }

  void _follow(Outbox outbox) {
    outbox.items.addListener(_mirror);
    outbox.progress.addListener(_mirror);
    _mirror();
  }

  /// The chat the user sees, or null.
  Chat? get top => _stack.value.lastOrNull;

  /// What happens, for the app's analytics and sounds.
  Stream<ChatEvent> get events => _events.stream;

  /// Sets the package up with [config]; once, before [login] (a second call signs out first).
  static Future<void> init(MessagingConfig config) => i._init(config);

  Future<void> _init(MessagingConfig config) async {
    if (_session != null) await logout();
    unawaited(_user?.cancel());
    _user = null;
    _config = config;
    // Given who is signed in, the package follows them itself.
    final user = config.user;
    if (user == null) return;
    _user = user.changes.listen((id) => unawaited(_signed(id)));
    await _signed(user.id);
  }

  StreamSubscription<String?>? _user;

  Future<void> _signed(String? id) => id == null || id.isEmpty ? logout() : login(id);

  /// [userId]'s inbox and outbox started; another user signed in before is signed out first.
  Future<ChatResult<void>> login(String userId) async {
    if (!ChatIds.valid(userId)) return const ChatFailed(ChatFailure.invalid);
    if (_session?.uid == userId) return const ChatOk(null);
    await logout();
    final s = _session = ChatSession(userId, _config, _events);
    final outbox = _outbox = Outbox(s);
    _follow(outbox);
    _inbox.onRow = (row) => _chatOf(row.threadId)?.follow(row);
    await _inbox.start(s);
    await outbox.start();
    return const ChatOk(null);
  }

  /// Everything of the user dropped from memory (this phone's copy stays for their next login); this phone gets no
  /// more of their pushes.
  Future<void> logout() async {
    final s = _session;
    if (s == null) return;
    if (_device case final d?) await guard<void>(_config, 'device', () => _config.remote.device(s.uid, d.device, null));
    s.ended = true;
    for (final chat in [..._stack.value, ..._kept.values]) {
      chat.pause();
    }
    _stack.value = const [];
    _kept.clear();
    _inbox.close();
    _outbox?.close();
    _outbox = null;
    _mirror();
    _session = null;
  }

  Future<void> dispose() async {
    await logout();
    await _events.close();
  }

  /// The connection is back (or the app came to the front): what waits goes now, and the inbox hears everything again.
  Future<void> wake() async {
    if (_session == null) return;
    _outbox?.wake();
    await _inbox.refresh();
  }

  /// This phone ([deviceId], the app's own id for it) gets the user's pushes at [token] (a push service's address,
  /// given again whenever it changes).
  Future<ChatResult<void>> token(String deviceId, String token) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (deviceId.isEmpty || token.isEmpty) return const ChatFailed(ChatFailure.invalid);
    final done = await guard<void>(_config, 'device', () => _config.remote.device(s.uid, deviceId, token));
    if (done.ok) _device = (device: deviceId, token: token);
    return done;
  }

  /// A push came ([data], as the push service gave it): its message fetched onto the phone, and whether to show it.
  /// Null when it isn't a chat's push. Works without opening anything (in a background engine too, once logged in).
  Future<ChatResult<ChatNotice?>> push(Map<String, Object?> data) async {
    final p = ChatPush.parse(data);
    if (p == null) return const ChatOk(null);
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final open = _chatOf(p.threadId);
    if (open != null && _stack.value.contains(open)) {
      // Open: it fetches the message itself.
      await open.reach(p.seq);
    } else {
      await pull(s, p.threadId, upTo: p.seq);
    }
    final kept = await _config.local.messages(s.uid, p.threadId, before: p.seq + 1, limit: 1);
    final message = kept.where((m) => m.id == p.messageId).firstOrNull;
    if (message == null) return const ChatFailed(ChatFailure.unreachable);
    final content = message.content;
    final mentioned = content is TextMessage && content.mentions.contains(s.uid);
    final row = _inbox.row(p.threadId);
    final blocked = row?.partner != null && (await _config.blocks.among(s.uid, [row!.partner!])).isNotEmpty;
    final show = top?.id != p.threadId && message.from != s.uid && !message.content.silent && !blocked &&
        !_inbox.marks.value.isMuted(p.threadId, DateTime.now());
    var person = _inbox.person(message.from);
    if (person == null && _config.people != null) {
      try {
        person = (await _config.people!.people([message.from]))[message.from];
      } catch (error, stack) {
        tell(_config, error, stack, 'push people');
      }
    }
    final notice = ChatNotice(message: message, row: row, show: show, mentioned: mentioned, person: person);
    if (show) await quietly(_config, 'push show', () => _config.notifier.show(notice));
    return ChatOk(notice);
  }

  /// The user is here (the app came to the front): the others see them online.
  Future<ChatResult<void>> online() => _presence(true);

  /// The user went (the app went to the back): the others see when they last were here.
  Future<ChatResult<void>> offline() => _presence(false);

  Future<ChatResult<void>> _presence(bool on) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    return guard(_config, 'presence', () => _config.remote.presence(s.uid, online: on));
  }

  /// Whether each of [ids] is here, and when they last were, as it changes.
  Stream<Map<String, ChatPresence>> presence(List<String> ids) => _config.remote.watchPresence(ids.where(ChatIds.valid).toList());

  Chat? _chatOf(String threadId) => _stack.value.where((c) => c.id == threadId).firstOrNull ?? _kept[threadId];

  /// A [Thread] (the user's one chat with someone, found or made) or a [Group] (a new one), opened.
  Future<ChatResult<Chat>> start(ChatStart start) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final made = await create(start);
    if (made case ChatFailed(:final failure)) return ChatFailed(failure);
    return _open(s, (made as ChatOk<ChatThread>).value);
  }

  /// A [Thread] or [Group] found or made, without opening it (a match made in the background).
  Future<ChatResult<ChatThread>> create(ChatStart start) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final made = switch (start) {
      Thread(:final user) when ChatIds.valid(user) && user != s.uid => await guard<ChatThread>(_config, 'start', () => _config.remote.pair(s.uid, user)),
      Group(:final members, :final title) when members.every(ChatIds.valid) && title.length <= _config.limits.title => await guard<ChatThread>(
        _config,
        'start',
        () => _config.remote.group(s.uid, members, title: title),
      ),
      _ => const ChatFailed<ChatThread>(ChatFailure.invalid),
    };
    if (made case ChatOk(:final value)) s.emit(ChatEvent(ChatEventKind.started, threadId: value.id));
    return made;
  }

  /// The chat [threadId] closed for everyone without opening it (a block): nobody can write in it again.
  Future<ChatResult<void>> end(String threadId) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final open = _chatOf(threadId);
    if (open != null) return open.end();
    final done = await guard<void>(_config, 'end', () => _config.remoteOf(threadId).close(threadId, s.uid));
    if (done.ok) s.emit(ChatEvent(ChatEventKind.ended, threadId: threadId));
    return done;
  }

  /// The chat [id] opened and put on top of the stack (already open: moved to the top).
  Future<ChatResult<Chat>> open(String id) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (!ChatIds.valid(id)) return const ChatFailed(ChatFailure.invalid);
    final known = _chatOf(id);
    if (known != null) return _open(s, known.info.value);
    final row = _inbox.row(id);
    final partner = row?.partner;
    if (row != null && row.kind == ChatKind.thread && partner != null) {
      // A thread's members are in its row: nothing read.
      return _open(s, ChatThread(id: id, kind: ChatKind.thread, members: [s.uid, partner]..sort(), at: row.at, closed: row.closed, seq: row.seq));
    }
    final found = await guard<ChatThread>(_config, 'open', () => _config.remoteOf(id).thread(id));
    if (found case ChatFailed(:final failure)) return ChatFailed(failure);
    return _open(s, (found as ChatOk<ChatThread>).value);
  }

  Future<ChatResult<Chat>> _open(ChatSession s, ChatThread thread) async {
    final onStack = _stack.value.where((c) => c.id == thread.id).firstOrNull;
    final chat = onStack ?? _kept.remove(thread.id) ?? Chat(s, _outbox!, thread, onReport: report);
    chat.muted = () => _inbox.marks.value.isMuted(chat.id, DateTime.now());
    if (onStack == null) await chat.resume(_inbox.row(thread.id));
    final below = top;
    _stack.value = [..._stack.value.where((c) => c != chat), chat];
    if (below != chat) below?.top = false;
    chat.top = true;
    unawaited(_inbox.unflag(chat.id));
    s.emit(ChatEvent(ChatEventKind.opened, threadId: chat.id));
    return ChatOk(chat);
  }

  /// [chat] taken off the stack (only on this phone); the one under it is seen again.
  void close(Chat chat) {
    if (!_stack.value.contains(chat)) return;
    chat.pause();
    _stack.value = [..._stack.value.where((c) => c != chat)];
    _kept[chat.id] = chat;
    while (_kept.length > _config.limits.open) {
      _kept.remove(_kept.keys.first);
    }
    top?.top = true;
    _session?.emit(ChatEvent(ChatEventKind.closed, threadId: chat.id));
  }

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

  /// The messages on this phone whose words hold [text], newest first (in [threadId] only when given); what the phone
  /// hasn't kept isn't found.
  Future<ChatResult<List<Message>>> search(String text, {String? threadId}) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (text.trim().isEmpty || text.length > _config.limits.text) return const ChatFailed(ChatFailure.invalid);
    return guard(_config, 'search', () async => ChatOk(await _config.local.search(s.uid, text, threadId: threadId, limit: _config.limits.found)));
  }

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
