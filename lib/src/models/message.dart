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
    this.status = MessageStatus.sent,
  });

  final String id;
  final String threadId;
  final String from;
  final DateTime at;
  final MessageContent content;
  final int seq;
  final String? replyTo;
  final MessageStatus status;

  Message copyWith({int? seq, MessageStatus? status, MessageContent? content, DateTime? at}) => Message(
    id: id,
    threadId: threadId,
    from: from,
    at: at ?? this.at,
    content: content ?? this.content,
    seq: seq ?? this.seq,
    replyTo: replyTo,
    status: status ?? this.status,
  );

  /// As the server keeps it; with [local], its files' paths on this phone too.
  Map<String, Object?> toJson({bool local = false}) => {
    'id': id,
    'from': from,
    'at': at.millisecondsSinceEpoch,
    'seq': seq,
    'reply': ?replyTo,
    'content': content.toJson(local: local),
  };

  /// [value] as a message of [threadId] from one of [members]; null when anything isn't right. With [local], as
  /// this phone keeps it (files may be on the phone only).
  static Message? parse(Object? value, {required String threadId, required Iterable<String> members, required ChatLimits limits, bool local = false}) {
    if (value is! Map) return null;
    final id = value['id'], from = value['from'], at = value['at'], seq = value['seq'] ?? 0, reply = value['reply'];
    if (!ChatIds.valid(id) || from is! String || !members.contains(from) || at is! int || seq is! int || seq < 0) return null;
    if (reply != null && !ChatIds.valid(reply)) return null;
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
    );
  }
}
