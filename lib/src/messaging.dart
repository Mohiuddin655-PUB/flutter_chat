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
import 'models/chat_page.dart';
import 'models/chat_person.dart';
import 'models/chat_push.dart';
import 'models/chat_report.dart';
import 'models/chat_result.dart';
import 'models/chat_start.dart';
import 'models/chat_thread.dart';
import 'models/message.dart';
import 'models/outbox_item.dart';
import 'models/send_result.dart';
import 'models/message_content.dart';

part 'messaging_live.dart';
part 'messaging_people.dart';

/// The one way in: the app calls [Messaging.init] once (with a ChatUser, the package logs users in and out itself);
/// the inbox and each chat are made by the package.
class Messaging with _MessagingLive, _MessagingPeople {
  Messaging._();

  /// The one instance.
  static final i = Messaging._();

  @override
  MessagingConfig _config = MessagingConfig();
  @override
  ChatSession? _session;
  @override
  Outbox? _outbox;
  @override
  final Inbox _inbox = Inbox();
  final _events = StreamController<ChatEvent>.broadcast();
  @override
  final _stack = ValueNotifier<List<Chat>>(const []);

  /// Closed chats kept for their next open, the least used first.
  final _kept = <String, Chat>{};

  /// What [init] was given.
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
    final up = [
      for (final i in _waiting.value)
        if (i.waiting && i.up.length < i.message.content.files.length) i,
    ];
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

  @override
  void _follow(Outbox outbox) {
    outbox.items.addListener(_mirror);
    outbox.progress.addListener(_mirror);
    _mirror();
  }

  /// The chat the user sees, or null.
  @override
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

  /// [userId]'s inbox and outbox started; another user signed in before is signed out first. Asked again while it
  /// runs for the same user, it gives the same login: done only once their outbox is loaded.
  Future<ChatResult<void>> login(String userId) async {
    if (!ChatIds.valid(userId)) return const ChatFailed(ChatFailure.invalid);
    if (_session?.uid == userId) return _starting ?? const ChatOk(null);
    final starting = _starting = _start(userId);
    try {
      return await starting;
    } finally {
      if (_starting == starting) _starting = null;
    }
  }

  /// The login running now, if any.
  Future<ChatResult<void>>? _starting;

  Future<ChatResult<void>> _start(String userId) async {
    await logout();
    final s = _session = ChatSession(userId, _config, _events);
    final outbox = _outbox = Outbox(s);
    _follow(outbox);
    _inbox.onRow = (row) {
      _chatOf(row.threadId)?.follow(row);
      unawaited(outbox.check(row));
    };
    await _inbox.start(s);
    await outbox.start();
    // The rest of the inbox in step: all of it the first time, only what changed since after that.
    unawaited(_inbox.sync());
    // Rows heard before the outbox had loaded: their failed messages checked too.
    for (final row in _inbox.chats.value) {
      unawaited(outbox.check(row));
    }
    return const ChatOk(null);
  }

  /// Everything of the user dropped from memory (this phone's copy stays for their next login); this phone gets no
  /// more of their pushes.
  @override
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

  /// Signs out and stops telling events, for good.
  Future<void> dispose() async {
    await logout();
    await _events.close();
  }

  /// The connection is back (or the app came to the front): what waits goes now, and the inbox reads only the rows that
  /// changed meanwhile (its newest page is heard live all along).
  Future<void> wake() async {
    if (_session == null) return;
    _outbox?.wake();
    await _inbox.sync();
  }

  @override
  Chat? _chatOf(String threadId) => _stack.value.where((c) => c.id == threadId).firstOrNull ?? _kept[threadId];

  /// A [Thread] (the user's one chat with someone, found or made) or a [Group] (a new one), opened.
  Future<ChatResult<Chat>> start(ChatStart start) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    final made = await create(start);
    if (made case ChatFailed(:final failure)) return ChatFailed(failure);
    return _activate(s, (made as ChatOk<ChatThread>).value);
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

  /// The chat [id] made active, for a page that shows it (or work done in it with none): its messages heard live, put on
  /// top of the stack (already active: moved to the top) and marked read. [deactivate] undoes it. It shows nothing; to
  /// show a chat's page, [open].
  Future<ChatResult<Chat>> activate(String id) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (!ChatIds.valid(id)) return const ChatFailed(ChatFailure.invalid);
    final known = _chatOf(id);
    if (known != null) return _activate(s, known.info.value);
    final found = await _thread(s, id);
    if (found case ChatFailed(:final failure)) return ChatFailed(failure);
    return _activate(s, (found as ChatOk<ChatThread>).value);
  }

  /// The chat [id], from its inbox row when it is a thread (nothing read), else from the server.
  Future<ChatResult<ChatThread>> _thread(ChatSession s, String id) async {
    final row = _inbox.row(id);
    final partner = row?.partner;
    if (row != null && row.kind == ChatKind.thread && partner != null) {
      // A thread's members are in its row: nothing read.
      return ChatOk(ChatThread(id: id, kind: ChatKind.thread, members: [s.uid, partner]..sort(), at: row.at, closed: row.closed, seq: row.seq));
    }
    return guard<ChatThread>(_config, 'open', () => _config.remoteOf(id).thread(id));
  }

  /// [content] sent to the user's chat [id] without opening it (a share from another app): as [Chat.send] would, through
  /// the outbox, but the chat isn't made active, marked read or told as opened.
  Future<SendResult> sendTo(String id, MessageContent content) async {
    final found = await _find(id);
    if (found case ChatFailed(:final failure)) return SendInvalid(failure);
    return (found as ChatOk<Chat>).value.send(content);
  }

  /// The chat [id] without opening it (a forward's target): the open or kept one, else made and kept.
  Future<ChatResult<Chat>> _find(String id) async {
    final s = _session;
    if (s == null) return const ChatFailed(ChatFailure.signedOut);
    if (!ChatIds.valid(id)) return const ChatFailed(ChatFailure.invalid);
    if (_chatOf(id) case final known?) return ChatOk(known);
    final found = await _thread(s, id);
    if (found case ChatFailed(:final failure)) return ChatFailed(failure);
    final chat = Chat(s, _outbox!, (found as ChatOk<ChatThread>).value, onReport: report, onFind: _find);
    _park(chat);
    return ChatOk(chat);
  }

  /// [chat] kept for its next open, [ChatLimits.open] at most: the least used goes first.
  void _park(Chat chat) {
    _kept
      ..remove(chat.id)
      ..[chat.id] = chat;
    while (_kept.length > _config.limits.open) {
      _kept.remove(_kept.keys.first);
    }
  }

  Future<ChatResult<Chat>> _activate(ChatSession s, ChatThread thread) async {
    final onStack = _stack.value.where((c) => c.id == thread.id).firstOrNull;
    final chat = onStack ?? _kept.remove(thread.id) ?? Chat(s, _outbox!, thread, onReport: report, onFind: _find);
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

  /// [chat] taken off the stack (only on this phone), no longer heard live, and kept for its next [activate]; the one under
  /// it is seen again.
  void deactivate(Chat chat) {
    if (!_stack.value.contains(chat)) return;
    chat.pause();
    _stack.value = [..._stack.value.where((c) => c != chat)];
    _park(chat);
    top?.top = true;
    _session?.emit(ChatEvent(ChatEventKind.closed, threadId: chat.id));
  }

  /// The inbox's chats' missing messages kept on this phone, [limit] chats at most, the newest first, one after another
  /// and none open now: so search finds words in chats never opened here. Nothing is shown, told or marked read, and a
  /// chat with nothing new reads nothing.
  Future<void> prefetch({int limit = 30}) async {
    final s = _session;
    if (s == null) return;
    for (final row in _inbox.chats.value.take(limit)) {
      if (_session != s) return;
      if (_stack.value.any((c) => c.id == row.threadId)) continue;
      if (await _find(row.threadId) case ChatOk(:final value)) await value.prefetch(row);
    }
  }

  /// Chat [id]'s page shown over whatever shows, by the app's [ChatScreens] (from anywhere: a list, a match, a
  /// notification); already shown, it comes to the front instead of a second one. Completes once the page has gone.
  /// Without [MessagingConfig.screens] it shows nothing.
  Future<void> open(String id) async {
    if (_session == null || !ChatIds.valid(id)) return;
    await _config.screens?.show(id);
  }

  /// Chat [id]'s page gone, back to the page under it; nothing when it isn't shown.
  void close(String id) => _config.screens?.hide(id);
}
