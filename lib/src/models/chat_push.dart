import '../ids.dart';
import 'chat_person.dart';
import 'inbox_entry.dart';
import 'message.dart';

/// What a push carries for a chat: which chat, which message and its seq, never its words (the phone fetches them).
/// An app's server sends exactly these keys (string values, as push data are) in its push's data.
class ChatPush {
  const ChatPush({required this.threadId, required this.messageId, required this.seq});

  static const threadKey = 'chat_thread', messageKey = 'chat_message', seqKey = 'chat_seq';

  final String threadId;
  final String messageId;
  final int seq;

  Map<String, String> toData() => {threadKey: threadId, messageKey: messageId, seqKey: '$seq'};

  /// [data] as a chat's push; null when it is another kind of push.
  static ChatPush? parse(Map<String, Object?> data) {
    final threadId = data[threadKey], messageId = data[messageKey], seq = int.tryParse('${data[seqKey]}');
    if (!ChatIds.valid(threadId) || !ChatIds.valid(messageId) || seq == null || seq < 1) return null;
    return ChatPush(threadId: threadId as String, messageId: messageId as String, seq: seq);
  }
}

/// What a push came to: the message (now on the phone), its inbox row, and whether to show a notification (not the
/// chat the user is looking at, not muted, not the user's own, not an event) and whether it names the user.
class ChatNotice {
  const ChatNotice({required this.message, required this.show, required this.mentioned, this.row, this.person});

  final Message message;
  final InboxEntry? row;
  final bool show;
  final bool mentioned;

  /// Who sent it, as the app's ChatPeople tells.
  final ChatPerson? person;
}
