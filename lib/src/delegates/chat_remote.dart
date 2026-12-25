import '../models/send_mode.dart';
import '../models/chat_live.dart';
import '../models/chat_member.dart';
import '../models/chat_page.dart';
import '../models/chat_result.dart';
import '../models/chat_thread.dart';
import '../models/inbox_entry.dart';
import '../models/message.dart';

/// The server, whatever it is (Firebase, a socket server over SQL or MongoDB, a team's own): every adapter keeps this
/// contract. Messages are ordered by [Message.seq], which the server gives (1, 2, 3… per chat), so a chat asks only
/// for what it hasn't got. Every answer is a [ChatResult]; a stream may end with an error, which the package takes
/// as the server being unreachable and listens again later.
abstract interface class ChatRemote {
  /// [uid]'s inbox rows, newest first, [limit] at a time; [after] is the last page's [ChatPage.next]. A server may
  /// leave rows out of a page (one that isn't to show yet), so a page may hold fewer than [limit], even none, with more
  /// after it: only a null [ChatPage.next] says there are no more, here, in [inboxChanged] and in [watchInbox].
  Future<ChatResult<ChatPage<InboxEntry>>> inbox(String uid, {String? after, required int limit});

  /// Where the page after [row] starts: the [after] of [inbox] that reads on from it (a page's [ChatPage.next] when
  /// [row] is its last), so a phone that kept rows down to [row] reads on from there.
  String inboxAfter(InboxEntry row);

  /// [uid]'s rows changed at [since] or after (their [InboxEntry.updated]), the earliest changed first, [limit] at a
  /// time ([after] is the last page's [ChatPage.next]): read once, so a phone that keeps the whole inbox reads only what
  /// changed. Rows no newer app or server wrote since have no time and are left out.
  Future<ChatResult<ChatPage<InboxEntry>>> inboxChanged(String uid, {required DateTime since, String? after, required int limit});

  /// [uid]'s chats whose row was removed at [since] or after (a partner's account deleted, taken out of a chat), [limit]
  /// at most, read once: a phone keeping the whole inbox drops them.
  Future<ChatResult<List<String>>> inboxRemoved(String uid, {required DateTime since, required int limit});

  /// [uid]'s removed-chat marks older than [before] taken away: every phone has dropped those chats by then (a phone
  /// away longer reads every row again).
  Future<ChatResult<void>> inboxForgetRemoved(String uid, {required DateTime before});

  /// [uid]'s newest [limit] rows, each time one of them changes (all of them each time); [ChatPage.next] is null only
  /// when the inbox holds no older ones.
  Stream<ChatPage<InboxEntry>> watchInbox(String uid, {required int limit});

  /// Chat [id], with its members; notFound when it isn't there.
  Future<ChatResult<ChatThread>> thread(String id);

  /// [me] and [other]'s one thread: found, or made with both rows; never a second one, whoever asks.
  Future<ChatResult<ChatThread>> pair(String me, String other);

  /// A new group of [owner] and [members], called [title], with every member's row.
  Future<ChatResult<ChatThread>> group(String owner, List<String> members, {String title = ''});

  /// A thread's members, [limit] at a time, the first who joined first.
  Future<ChatResult<ChatPage<ChatMember>>> members(String threadId, {String? after, required int limit});

  /// [ids] added to a group by [by] (its owner or an admin), each with their row.
  Future<ChatResult<void>> add(String threadId, String by, List<String> ids);

  /// [id] taken out of a group by [by] (themselves, the owner or an admin), with their row.
  Future<ChatResult<void>> remove(String threadId, String by, String id);

  /// The messages after [seq], oldest first, [limit] at most; [ChatPage.next] is set when more are left. [last], when
  /// known (the chat's row), is its newest seq, so the remote needn't look it up; a remote that finds it behind looks.
  Future<ChatResult<ChatPage<Message>>> since(String threadId, int seq, {required int limit, int? last});

  /// The messages before [seq], oldest first, [limit] at most; [ChatPage.next] is set when older ones are left.
  Future<ChatResult<ChatPage<Message>>> before(String threadId, int seq, {required int limit});

  /// Each new message after [after], alone, as it comes.
  Stream<Message> watch(String threadId, {required int after});

  /// [message] kept with the next seq, and every member's row told; the same id twice keeps it once (its first seq).
  /// A silent one (an edit, an unsend, a reaction: [MessageContent.silent]) moves only the rows' seq: their last
  /// line, time and unread stay; a disappearing one ([Message.expiresAt]) leaves the rows' preview empty. Gives the
  /// message with its seq. [mode] says who writes it (a remote with one way only ignores it); with [fallback], a
  /// server send that can't reach the server is tried as an app send.
  Future<ChatResult<Message>> send(Message message, List<String> members, {SendMode mode = SendMode.app, bool fallback = true});

  /// [uid] has read up to [seq]: their unread is 0, their receipt seen (and delivered) moves on; with [receipts], the
  /// others see it as seen.
  Future<ChatResult<void>> read(String uid, String threadId, int seq, {required bool receipts});

  /// [uid] has [threadId]'s messages up to [seq] on their phone (their receipt's delivered moves on, never back).
  Future<ChatResult<void>> deliver(String uid, String threadId, int seq);

  /// Every member's receipt, each time one changes.
  Stream<Map<String, ChatReceipt>> watchReceipts(String threadId);

  /// [uid]'s device [deviceId] gets pushes at [token] (a push service's address); a null [token] stops them.
  Future<ChatResult<void>> device(String uid, String deviceId, String? token);

  /// Closed for every member by [by]: nothing can be written in it again.
  Future<ChatResult<void>> close(String threadId, String by);

  /// The messages in [uid]'s chats (in [threadId] only when given) whose words hold [text], newest first, at most
  /// [limit], as the chat shows them (edits applied; unsent, expired and events left out); [ChatFailure.unsupported]
  /// where the server can't search (or its messages are sealed).
  Future<ChatResult<List<Message>>> search(String uid, String text, {String? threadId, required int limit});

  /// Every thread of [uid] gone as the server allows (their account is going).
  Future<ChatResult<void>> wipe(String uid);
}
