part of 'memory_remote.dart';

/// [MemoryRemote]'s search over its users' chats.
mixin _MemorySearch {
  Map<String, ChatThread> get _threads;
  Map<String, List<Message>> get _messages;
  ChatResult<T>? _offline<T>();

  Future<ChatResult<List<Message>>> search(String uid, String text, {String? threadId, required int limit}) async {
    if (_offline<List<Message>>() case final failed?) return failed;
    final needle = text.trim().toLowerCase();
    if (needle.isEmpty) return const ChatFailed(ChatFailure.invalid);
    final now = DateTime.now();
    final found = [
      for (final MapEntry(key: id, value: messages) in _messages.entries)
        if ((threadId == null || id == threadId) && (_threads[id]?.members.contains(uid) ?? false))
          for (final m in messages)
            if (!m.content.silent && !m.expired(now) && m.content.words.toLowerCase().contains(needle)) m,
    ]..sort((a, b) => b.at.compareTo(a.at));
    return ChatOk(found.take(limit).toList());
  }
}
