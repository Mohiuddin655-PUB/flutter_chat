import '../ids.dart';
import '../limits.dart';
import 'message_content.dart';

/// Where a message is: on its way ([sending]), taken by the server ([sent]), or refused ([failed]).
/// Where one of the user's messages is.
enum MessageStatus {
  /// Waiting in the outbox.
  sending,

  /// Kept by the server.
  sent,

  /// Refused by the server.
  failed,
}

/// One message of a chat: who wrote it and when, its place in the chat ([seq]: 0 until the server takes it), the
/// message it answers ([replyTo]) and what it says ([content]).
class Message {
  /// Message [id] of [threadId], from [from] at [at], holding [content].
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
    this.labels,
  });

  /// Its id ([ChatIds.next]), the same on every phone.
  final String id;
  /// The chat it is in.
  final String threadId;
  /// Who sent it.
  final String from;
  /// When it was written.
  final DateTime at;
  /// What it holds.
  final MessageContent content;
  /// Its place in the chat, given by the server (0 until it is kept).
  final int seq;
  /// What its sender's phone found in it (the app's own names), so the other phones need not check it again: empty for
  /// nothing found, null when it wasn't checked (an older app's).
  final List<String>? labels;

  /// The message it quotes.
  final String? replyTo;

  /// The message whose replies this is one of (a reply thread), or null in the chat itself.
  final String? root;
  /// Sending, sent or failed.
  final MessageStatus status;

  /// Sent on from another chat.
  final bool forwarded;

  /// When it disappears for everyone (a disappearing message), or never when null.
  final DateTime? expiresAt;

  /// As a chat shows it, after its events: when it was last edited, whether it was unsent, and its reactions (each
  /// emoji's people). Never kept: a chat works them out from the events.
  final DateTime? editedAt;
  /// Taken back by its sender.
  final bool unsent;
  /// Pinned in the chat.
  final bool pinned;
  /// Each emoji on it, and who put it there.
  final Map<String, Set<String>> reactions;

  /// Worth finding in a search: words the chat still shows (not an event, not unsent, not gone).
  bool searchable(DateTime now) => !content.silent && !unsent && !expired(now) && content.words.trim().isNotEmpty;

  /// Gone (a disappearing message past its time).
  bool expired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  /// The same message with what is given changed.
  Message copyWith({
    int? seq,
    MessageStatus? status,
    MessageContent? content,
    DateTime? at,
    DateTime? editedAt,
    bool? unsent,
    bool? pinned,
    Map<String, Set<String>>? reactions,
    List<String>? labels,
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
    labels: labels ?? this.labels,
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
    // One string, as CDB keeps no empty list.
    'labels': ?labels?.join(','),
    'expires': ?expiresAt?.millisecondsSinceEpoch,
    'content': content.toJson(local: local),
    // How the phone last showed it, so search and a first look need no events.
    if (local && unsent) 'unsent': true,
    if (local && pinned) 'pinned': true,
    if (local) 'edited': ?editedAt?.millisecondsSinceEpoch,
  };

  /// [value] as a message of [threadId] from one of [members]; null when anything isn't right. With [local], as
  /// this phone keeps it (files may be on the phone only).
  static Message? parse(Object? value, {required String threadId, required Iterable<String> members, required ChatLimits limits, bool local = false}) {
    if (value is! Map) return null;
    final id = value['id'], from = value['from'], at = value['at'], seq = value['seq'] ?? 0, reply = value['reply'], root = value['root'];
    final forwarded = value['fwd'] ?? false, expires = value['expires'];
    if (forwarded is! bool || (expires != null && expires is! int)) return null;
    final unsent = local && value['unsent'] == true, pinned = local && value['pinned'] == true, edited = local ? value['edited'] : null;
    if (!ChatIds.valid(id) || from is! String || !members.contains(from) || at is! int || seq is! int || seq < 0) return null;
    if ((reply != null && !ChatIds.valid(reply)) || (root != null && !ChatIds.valid(root))) return null;
    // Labels that aren't a short string are left out: the message is then checked as an unlabelled one.
    final labels = value['labels'];
    final found = labels is String && labels.length <= 100 ? [for (final l in labels.split(',')) if (l.isNotEmpty) l] : null;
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
      labels: found,
      expiresAt: expires == null ? null : DateTime.fromMillisecondsSinceEpoch(expires as int),
      unsent: unsent,
      pinned: pinned,
      editedAt: edited is int ? DateTime.fromMillisecondsSinceEpoch(edited) : null,
    );
  }
}
