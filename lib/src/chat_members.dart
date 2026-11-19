part of 'chat.dart';

/// [Chat]'s members, leaving or ending it, and reporting it.
mixin _ChatMembers {
  ChatSession get _s;
  ValueNotifier<ChatThread> get _info;
  ChatRemote get _remote;
  String get id;
  Future<List<ChatResult<void>>> Function(List<ChatReportBase> reports) get onReport;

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
