import '../delegates/chat_files.dart';
import '../models/chat_failure.dart';
import '../models/chat_file.dart';
import '../models/chat_result.dart';

/// Files "up" in memory only: the default [ChatFiles]. A file's link is its path on this phone.
class MemoryFiles implements ChatFiles {
  final _kept = <String, ChatFile>{};

  @override
  Future<ChatResult<ChatFile>> put(
    ChatFile file, {
    required String threadId,
    required String messageId,
    required int n,
    required String sender,
    required List<String> members,
    void Function(double done)? progress,
  }) async {
    final path = 'memory/$threadId/$messageId/$n';
    _kept[path] = file;
    progress?.call(1);
    return ChatOk(file.up(path));
  }

  @override
  Future<ChatResult<ChatFile>> copy(
    ChatFile file, {
    required String threadId,
    required String messageId,
    required int n,
    required String sender,
    required List<String> members,
  }) async {
    final from = _kept[file.remote];
    if (from == null) return const ChatFailed(ChatFailure.notFound);
    final path = 'memory/$threadId/$messageId/$n';
    _kept[path] = from;
    return ChatOk(file.up(path));
  }

  @override
  Future<ChatResult<String>> link(ChatFile file) async {
    final remote = file.remote;
    if (remote == null) return file.local == null ? const ChatFailed(ChatFailure.notFound) : ChatOk(file.local!);
    final kept = _kept[remote];
    return kept == null ? const ChatFailed(ChatFailure.notFound) : ChatOk(kept.local ?? remote);
  }

  @override
  Future<ChatResult<void>> cancel(String threadId, String messageId) async {
    _kept.removeWhere((path, _) => path.startsWith('memory/$threadId/$messageId/'));
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> wipe(String threadId) async {
    _kept.removeWhere((path, _) => path.startsWith('memory/$threadId/'));
    return const ChatOk(null);
  }
}
