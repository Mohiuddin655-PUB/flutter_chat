part of 'messaging.dart';

/// [Messaging]'s pushes, presence and this phone's push address.
mixin _MessagingLive {
  ChatSession? get _session;
  MessagingConfig get _config;
  Inbox get _inbox;
  ValueNotifier<List<Chat>> get _stack;
  Chat? get top;
  Chat? _chatOf(String threadId);

  /// This phone's push address, as last given ([token]).
  ({String device, String token})? _device;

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
        !_inbox.marks.value.isMuted(p.threadId, DateTime.now()) && await _config.notifier.allows(message);
    var person = _inbox.person(message.from);
    // One shown says who it is as they are now; the inbox's stands when that can't be told.
    if (show && _config.people != null) {
      try {
        person = (await _config.people!.people([message.from]).timeout(_config.limits.timeout))[message.from] ?? person;
      } on Object catch (error, stack) {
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
}
