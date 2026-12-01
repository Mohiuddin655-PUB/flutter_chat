part of 'outbox.dart';

/// An outbox's failed messages that went after all (their answer was lost on the way): found in their chat, or by a
/// look at it when its row shows a newer message of the user's, and cleared, so nothing says "not sent" for them.
extension OutboxLanded on Outbox {
  /// Messages the server holds (heard back in their chat): a failed copy of one left here went after all (its answer was
  /// lost on the way), so it is done, not failed, and says "not sent" nowhere.
  Future<void> landed(Iterable<String> ids) async {
    final held = ids.toSet();
    final done = [for (final i in items.value) if (!i.waiting && held.contains(i.id)) i];
    if (done.isEmpty) return;
    final gone = {for (final i in done) i.id};
    await _change((kept) => [...kept.where((i) => !gone.contains(i.id))]);
    for (final item in done) {
      await _drop(item);
    }
  }

  /// Chat [row]'s failed messages, when its newest message is the user's and newer than when it was last checked: its
  /// newest messages read once, and the failed ones found there cleared ([landed]), so its row stops saying "not sent"
  /// though the chat is never opened. Nothing is read while none of its messages failed.
  Future<void> check(InboxEntry row) async {
    final failed = items.value.where((i) => !i.waiting && i.message.threadId == row.threadId).length;
    if (failed == 0 || row.from != _s.uid || row.seq <= (_checked[row.threadId] ?? 0)) return;
    _checked[row.threadId] = row.seq;
    final page = await guard<ChatPage<Message>>(
      _s.config,
      'outbox check',
      () => _s.config.remoteOf(row.threadId).before(row.threadId, row.seq + 1, limit: failed + Outbox._checkMargin),
    );
    if (page case ChatOk(:final value)) await landed([for (final m in value.items) m.id]);
  }
}
