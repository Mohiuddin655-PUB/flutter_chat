import '../models/chat_file.dart';
import '../models/chat_result.dart';

/// Where a message's files are kept (Firebase Storage, S3, a team's own): up, a link to show, and gone.
abstract interface class ChatFiles {
  /// [file] (on this phone) up as file [n] of [messageId] in [threadId], only [members] may read it; [progress] from
  /// 0 to 1. Gives the file with its [ChatFile.remote].
  Future<ChatResult<ChatFile>> put(
    ChatFile file, {
    required String threadId,
    required String messageId,
    required int n,
    required String sender,
    required List<String> members,
    void Function(double done)? progress,
  });

  /// [file] (already up, in another chat) copied as file [n] of [messageId] in [threadId], for its [members]: a
  /// forward. Gives the copy with its own [ChatFile.remote].
  Future<ChatResult<ChatFile>> copy(
    ChatFile file, {
    required String threadId,
    required String messageId,
    required int n,
    required String sender,
    required List<String> members,
  });

  /// A link the app can show [file] from.
  Future<ChatResult<String>> link(ChatFile file);

  /// [messageId]'s uploads stopped and what went up deleted.
  Future<ChatResult<void>> cancel(String threadId, String messageId);

  /// Every file of [threadId] deleted.
  Future<ChatResult<void>> wipe(String threadId);
}
