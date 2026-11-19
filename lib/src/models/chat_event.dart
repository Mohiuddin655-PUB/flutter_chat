import 'chat_failure.dart';

/// What kind of thing happened.
enum ChatEventKind {
  /// A chat was opened.
  opened,

  /// A chat was taken off the stack.
  closed,

  /// A thread or group was found or made.
  started,

  /// The server kept one of the user's messages.
  sent,

  /// A message came from someone else.
  received,

  /// The user read a chat.
  read,

  /// The server refused one of the user's messages.
  failed,

  /// The user blocked someone.
  blocked,

  /// The user unblocked someone.
  unblocked,

  /// The user left a group.
  left,

  /// A chat was closed for everyone.
  ended,

  /// The user sent a report.
  reported,
}

/// Something that happened, for the app's analytics and sounds; never a message's words.
class ChatEvent {
  /// [kind] happened, in [threadId] to [messageId] when they matter.
  const ChatEvent(this.kind, {this.threadId, this.messageId, this.failure});

  /// What happened.
  final ChatEventKind kind;
  /// The chat it happened in, when one did.
  final String? threadId;
  /// The message it happened to, when one did.
  final String? messageId;
  /// Why, when it failed.
  final ChatFailure? failure;
}
