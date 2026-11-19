import '../models/inbox_entry.dart';
import '../models/inbox_marks.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';

/// What this phone keeps for each account, so everything shows at once and offline: the inbox rows, each chat's
/// messages and how far they are in step with the server, the outbox, and the user's own marks. A lasting store (a
/// database on the phone) in an app; the default keeps it in memory only.
abstract interface class ChatLocal {
  Future<List<InboxEntry>> inbox(String uid);
  Future<void> saveInbox(String uid, List<InboxEntry> rows);

  /// [threadId]'s kept messages before [before] (all when null), the newest [limit], oldest first.
  Future<List<Message>> messages(String uid, String threadId, {int? before, required int limit});

  /// [messages] kept (one per id; a newer copy replaces the older).
  Future<void> saveMessages(String uid, String threadId, List<Message> messages);

  /// The seq up to which [threadId]'s messages are all kept; 0 for none.
  Future<int> synced(String uid, String threadId);
  Future<void> saveSynced(String uid, String threadId, int seq);

  Future<List<OutboxItem>> outbox(String uid);
  Future<void> saveOutbox(String uid, List<OutboxItem> items);

  Future<InboxMarks> marks(String uid);
  Future<void> saveMarks(String uid, InboxMarks marks);

  /// [uid]'s outbox taken (or kept) by [runner] until [until]; false while another runner holds it (the app and its
  /// background job never send at once). A lasting store keeps it where both can see it.
  Future<bool> lease(String uid, String runner, {required DateTime until});

  /// [runner] lets [uid]'s outbox go.
  Future<void> release(String uid, String runner);

  /// Everything of [uid] on this phone gone.
  Future<void> clear(String uid);
}
