import 'dart:async';

import '../models/chat_live.dart';

/// [MemoryRemote]'s passing state: receipts, who types, and who is here.
class MemoryLive {
  final _receipts = <String, Map<String, ChatReceipt>>{};
  final _typing = <String, Set<String>>{};
  final _presence = <String, ChatPresence>{};
  final _changes = StreamController<void>.broadcast();

  /// [uid]'s receipt in [threadId] moved on to at least [delivered] and [seen].
  void receipt(String threadId, String uid, {int delivered = 0, int seen = 0}) {
    final all = _receipts[threadId] ??= {};
    final old = all[uid] ?? const ChatReceipt();
    final d = [old.delivered, delivered, seen].reduce((a, b) => a > b ? a : b);
    final s = seen > old.seen ? seen : old.seen;
    all[uid] = ChatReceipt(delivered: d, seen: s);
    _changes.add(null);
  }

  void typing(String threadId, String uid, bool on) {
    final set = _typing[threadId] ??= {};
    on ? set.add(uid) : set.remove(uid);
    _changes.add(null);
  }

  void presence(String uid, bool online) {
    _presence[uid] = ChatPresence(online: online, lastSeen: DateTime.now());
    _changes.add(null);
  }

  void forget(String threadId) {
    _receipts.remove(threadId);
    _typing.remove(threadId);
  }

  /// [read] now, then each time something changes; heard from the moment it is listened to.
  Stream<T> watch<T>(T Function() read) {
    StreamSubscription<void>? sub;
    late final StreamController<T> out;
    out = StreamController<T>(
      onListen: () {
        sub = _changes.stream.listen((_) => out.add(read()));
        out.add(read());
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  Map<String, ChatReceipt> receiptsOf(String threadId) => {...?_receipts[threadId]};
  Set<String> typingIn(String threadId) => {...?_typing[threadId]};
  Map<String, ChatPresence> presenceOf(List<String> ids) => {for (final id in ids) id: _presence[id] ?? const ChatPresence()};
}
