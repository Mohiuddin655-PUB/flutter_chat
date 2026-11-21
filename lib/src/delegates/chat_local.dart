import '../models/inbox_entry.dart';
import '../models/inbox_marks.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';

/// What this phone keeps for each account, so everything shows at once and offline: the inbox rows, each chat's
/// messages and how far they are in step with the server, the outbox, and the user's own marks. A lasting store (a
/// database on the phone) in an app; the default keeps it in memory only.
abstract interface class ChatLocal {
  /// [uid]'s inbox rows, as last kept.
  Future<List<InboxEntry>> inbox(String uid);
  /// [uid]'s inbox rows kept, in place of the ones before.
  Future<void> saveInbox(String uid, List<InboxEntry> rows);

  /// [threadId]'s kept messages before [before] (all when null), the newest [limit], oldest first.
  Future<List<Message>> messages(String uid, String threadId, {int? before, required int limit});

  /// [messages] kept (one per id; a newer copy replaces the older).
  Future<void> saveMessages(String uid, String threadId, List<Message> messages);

  /// [ids] of [threadId] no longer kept (a message unsent, or deleted for this user).
  Future<void> removeMessages(String uid, String threadId, List<String> ids);

  /// Everything kept of [threadId] gone: its messages and how far it was in step (the user left it, or was taken
  /// out). Kept messages are saved before how far they go ([saveSynced]), so a crash in between only reads again.
  Future<void> forget(String uid, String threadId);

  /// The kept messages whose words hold [text] (any case), newest first, [limit] at most; in [threadId] only when
  /// given.
  Future<List<Message>> search(String uid, String text, {String? threadId, required int limit});

  /// The seq up to which [threadId]'s messages are all kept; 0 for none.
  Future<int> synced(String uid, String threadId);
  /// [threadId] has every message up to [seq] on this phone.
  Future<void> saveSynced(String uid, String threadId, int seq);

  /// [uid]'s outbox, oldest first.
  Future<List<OutboxItem>> outbox(String uid);
  /// [uid]'s outbox kept, in place of the one before.
  Future<void> saveOutbox(String uid, List<OutboxItem> items);
  /// [uid]'s outbox as kept now changed by [change] and kept, read and written at once (one transaction in a lasting
  /// store), so the app and its background job never write over each other's changes; gives it as kept.
  Future<List<OutboxItem>> changeOutbox(String uid, List<OutboxItem> Function(List<OutboxItem> kept) change);

  /// What [uid] set on their rows.
  Future<InboxMarks> marks(String uid);
  /// What [uid] set on their rows, kept.
  Future<void> saveMarks(String uid, InboxMarks marks);

  /// [path] (a file on this phone a message will send: a photo, a clip) copied where it stays until it is sent, even
  /// after a restart; gives the copy's path. (A store that keeps nothing may give [path] back.)
  Future<String> keepFile(String uid, String path);

  /// A copy [keepFile] made, no longer needed (sent, or dropped).
  Future<void> dropFile(String uid, String path);

  /// [uid]'s outbox taken (or kept) by [runner] until [until]; false while another runner holds it (the app and its
  /// background job never send at once). A lasting store keeps it where both can see it.
  Future<bool> lease(String uid, String runner, {required DateTime until});

  /// [runner] lets [uid]'s outbox go.
  Future<void> release(String uid, String runner);

  /// Everything of [uid] on this phone gone.
  Future<void> clear(String uid);
}
