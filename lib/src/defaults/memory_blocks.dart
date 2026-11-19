import '../delegates/chat_blocks.dart';
import '../models/chat_page.dart';
import '../models/chat_result.dart';

/// Blocks in memory only: the default [ChatBlocks].
class MemoryBlocks implements ChatBlocks {
  /// By uid, the people they blocked, the newest first.
  final _blocks = <String, List<String>>{};

  @override
  Future<ChatResult<void>> block(String uid, String other) async {
    final list = _blocks[uid] ??= [];
    list
      ..remove(other)
      ..insert(0, other);
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<void>> unblock(String uid, String other) async {
    _blocks[uid]?.remove(other);
    return const ChatOk(null);
  }

  @override
  Future<ChatResult<ChatPage<String>>> blocks(String uid, {String? after, required int limit}) async {
    final all = _blocks[uid] ?? const [];
    final start = (int.tryParse(after ?? '') ?? 0).clamp(0, all.length);
    final end = (start + limit).clamp(0, all.length);
    return ChatOk(ChatPage(all.sublist(start, end), next: end < all.length ? '$end' : null));
  }

  @override
  Future<Set<String>> among(String uid, Iterable<String> ids) async => {
    for (final id in ids)
      if ((_blocks[uid]?.contains(id) ?? false) || (_blocks[id]?.contains(uid) ?? false)) id,
  };
}
