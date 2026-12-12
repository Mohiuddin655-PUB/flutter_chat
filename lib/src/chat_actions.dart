part of 'chat.dart';

/// [Chat]'s editing, unsending, reacting, pinning and forwarding, and disappearing messages going.
mixin _ChatActions {
  ChatSession get _s;
  String get id;
  ValueNotifier<List<Message>> get _messages;
  Map<String, Message> get _kept;
  Future<ChatResult<Chat>> Function(String threadId) get onFind;
  Future<SendResult> send(MessageContent content, {String? id, String? replyTo, String? root, Duration? expires});
  void _show();
  Timer? _expiry;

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

  /// The replies to [root] (its reply thread), oldest first.
  List<Message> replies(String root) => [for (final m in _messages.value) if (m.root == root) m];

  /// The messages pinned in the chat, oldest first.
  List<Message> get pinned => [
    for (final m in _messages.value)
      if (m.pinned) m,
  ];

  /// [messageId] pinned for everyone in the chat, or taken off the pins.
  Future<SendResult> pin(String messageId) => _pin(messageId, true);
  Future<SendResult> unpin(String messageId) => _pin(messageId, false);

  Future<SendResult> _pin(String messageId, bool pin) {
    final m = _shown(messageId);
    if (m == null || m.unsent || m.seq == 0 || m.pinned == pin) return Future.value(const SendInvalid(ChatFailure.invalid));
    return send(PinMessage(messageId, pin: pin));
  }

  /// [messageId] sent on to the chat [to] (one of the user's), marked as forwarded; its files copied on the server.
  Future<SendResult> forward(String messageId, String to) async {
    final m = _shown(messageId);
    if (m == null || m.unsent || m.seq == 0 || m.content.silent) return const SendInvalid(ChatFailure.invalid);
    final found = await onFind(to);
    if (found case ChatFailed(:final failure)) return SendInvalid(failure);
    final files = [
      for (final f in m.content.files) ChatFile(remote: f.remote, size: f.size, type: f.type, width: f.width, height: f.height, blurhash: f.blurhash),
    ];
    final content = files.isEmpty ? m.content : m.content.withFiles(files);
    return (found as ChatOk<Chat>).value._post(content, forwarded: true);
  }

  /// Disappearing messages past their time dropped from this phone; the next one's time waited for.
  void _expire(List<Message> all, DateTime now) {
    _expiry?.cancel();
    final gone = [
      for (final m in all)
        if (m.expired(now) && _kept.containsKey(m.id)) m.id,
    ];
    if (gone.isNotEmpty) {
      _kept.removeWhere((key, _) => gone.contains(key));
      unawaited(quietly(_s.config, 'chat expire', () => _s.config.local.removeMessages(_s.uid, id, gone)));
    }
    final next = all
        .map((m) => m.expiresAt)
        .whereType<DateTime>()
        .where((at) => at.isAfter(now))
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    if (next != null) _expiry = Timer(next.difference(now), _show);
  }

  Message? _shown(String messageId) => _messages.value.where((m) => m.id == messageId).firstOrNull;
}
