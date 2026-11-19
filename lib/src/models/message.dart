import '../ids.dart';
import '../limits.dart';
import 'message_content.dart';

/// Where a message is: on its way ([sending]), taken by the server ([sent]), or refused ([failed]).
enum MessageStatus { sending, sent, failed }

/// One message of a chat: who wrote it and when, its place in the chat ([seq]: 0 until the server takes it), the
/// message it answers ([replyTo]) and what it says ([content]).
class Message {
  const Message({
    required this.id,
    required this.threadId,
    required this.from,
    required this.at,
    required this.content,
    this.seq = 0,
    this.replyTo,
    this.root,
    this.status = MessageStatus.sent,
    this.forwarded = false,
    this.expiresAt,
    this.editedAt,
    this.unsent = false,
    this.pinned = false,
    this.reactions = const {},
  });

  final String id;
  final String threadId;
  final String from;
  final DateTime at;
  final MessageContent content;
  final int seq;
  final String? replyTo;

  /// The message whose replies this is one of (a reply thread), or null in the chat itself.
  final String? root;
  final MessageStatus status;

  /// Sent on from another chat.
  final bool forwarded;

  /// When it disappears for everyone (a disappearing message), or never when null.
  final DateTime? expiresAt;

  /// As a chat shows it, after its events: when it was last edited, whether it was unsent, and its reactions (each
  /// emoji's people). Never kept: a chat works them out from the events.
  final DateTime? editedAt;
  final bool unsent;
  final bool pinned;
  final Map<String, Set<String>> reactions;

  /// Gone (a disappearing message past its time).
  bool expired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  Message copyWith({
    int? seq,
    MessageStatus? status,
    MessageContent? content,
    DateTime? at,
    DateTime? editedAt,
    bool? unsent,
    bool? pinned,
    Map<String, Set<String>>? reactions,
  }) => Message(
    id: id,
    threadId: threadId,
    from: from,
    at: at ?? this.at,
    content: content ?? this.content,
    seq: seq ?? this.seq,
    replyTo: replyTo,
    root: root,
    status: status ?? this.status,
    forwarded: forwarded,
    expiresAt: expiresAt,
    editedAt: editedAt ?? this.editedAt,
    unsent: unsent ?? this.unsent,
    pinned: pinned ?? this.pinned,
    reactions: reactions ?? this.reactions,
  );

  /// As the server keeps it; with [local], its files' paths on this phone too.
  Map<String, Object?> toJson({bool local = false}) => {
    'id': id,
    'from': from,
    'at': at.millisecondsSinceEpoch,
    'seq': seq,
    'reply': ?replyTo,
    'root': ?root,
    if (forwarded) 'fwd': true,
    'expires': ?expiresAt?.millisecondsSinceEpoch,
    'content': content.toJson(local: local),
  };

  /// [value] as a message of [threadId] from one of [members]; null when anything isn't right. With [local], as
  /// this phone keeps it (files may be on the phone only).
  static Message? parse(Object? value, {required String threadId, required Iterable<String> members, required ChatLimits limits, bool local = false}) {
    if (value is! Map) return null;
    final id = value['id'], from = value['from'], at = value['at'], seq = value['seq'] ?? 0, reply = value['reply'], root = value['root'];
    final forwarded = value['fwd'] ?? false, expires = value['expires'];
    if (forwarded is! bool || (expires != null && expires is! int)) return null;
    if (!ChatIds.valid(id) || from is! String || !members.contains(from) || at is! int || seq is! int || seq < 0) return null;
    if ((reply != null && !ChatIds.valid(reply)) || (root != null && !ChatIds.valid(root))) return null;
    final content = MessageContent.parse(value['content'], limits, local: local);
    if (content == null) return null;
    return Message(
      id: id as String,
      threadId: threadId,
      from: from,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      content: content,
      seq: seq,
      replyTo: reply as String?,
      root: root as String?,
      forwarded: forwarded,
      expiresAt: expires == null ? null : DateTime.fromMillisecondsSinceEpoch(expires as int),
    );
  }
}
