import '../models/chat_page.dart';
import '../models/chat_result.dart';

/// Who blocked whom (an app's own blocks, or the default's).
abstract interface class ChatBlocks {
  /// [uid] blocks [other].
  Future<ChatResult<void>> block(String uid, String other);
  /// [uid] unblocks [other].
  Future<ChatResult<void>> unblock(String uid, String other);

  /// The people [uid] blocked, the newest first, [limit] at a time.
  Future<ChatResult<ChatPage<String>>> blocks(String uid, {String? after, required int limit});

  /// Which of [ids] [uid] blocked, or who blocked [uid].
  Future<Set<String>> among(String uid, Iterable<String> ids);
}
