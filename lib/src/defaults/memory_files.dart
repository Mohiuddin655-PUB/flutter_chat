import '../delegates/chat_files.dart';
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
  Future<ChatResult<String>> link(ChatFile file) async => ChatOk(_kept[file.remote]?.local ?? file.local ?? file.remote ?? '');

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
