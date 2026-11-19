part of 'memory_remote.dart';

/// [MemoryRemote]'s passing state and push addresses: receipts, typing, presence and devices.
mixin _MemoryLiveParts {
  final _live = MemoryLive();

  /// Each user's devices and their push tokens (for tests to look at).
  final devices = <String, Map<String, String>>{};

  bool _member(String threadId, String uid);
  ChatResult<T>? _offline<T>();

  Future<ChatResult<void>> deliver(String uid, String threadId, int seq) async {
    if (_offline<void>() case final failed?) return failed;
    if (!_member(threadId, uid)) return const ChatFailed(ChatFailure.refused);
    _live.receipt(threadId, uid, delivered: seq);
    return const ChatOk(null);
  }

  Stream<Map<String, ChatReceipt>> watchReceipts(String threadId) => _live.watch(() => _live.receiptsOf(threadId));

  Future<ChatResult<void>> typing(String uid, String threadId, {required bool on}) async {
    if (_offline<void>() case final failed?) return failed;
    if (!_member(threadId, uid)) return const ChatFailed(ChatFailure.refused);
    _live.typing(threadId, uid, on);
    return const ChatOk(null);
  }

  Stream<Set<String>> watchTyping(String threadId) => _live.watch(() => _live.typingIn(threadId));

  Future<ChatResult<void>> presence(String uid, {required bool online}) async {
    if (_offline<void>() case final failed?) return failed;
    _live.presence(uid, online);
    return const ChatOk(null);
  }

  Stream<Map<String, ChatPresence>> watchPresence(List<String> ids) => _live.watch(() => _live.presenceOf(ids));

  Future<ChatResult<void>> device(String uid, String deviceId, String? token) async {
    if (_offline<void>() case final failed?) return failed;
    if (!ChatIds.valid(uid) || deviceId.isEmpty) return const ChatFailed(ChatFailure.invalid);
    token == null ? devices[uid]?.remove(deviceId) : (devices[uid] ??= {})[deviceId] = token;
    return const ChatOk(null);
  }
}
