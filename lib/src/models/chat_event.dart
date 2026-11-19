import 'chat_failure.dart';

enum ChatEventKind { opened, closed, started, sent, received, read, failed, blocked, unblocked, left, ended, reported }

/// Something that happened, for the app's analytics and sounds; never a message's words.
class ChatEvent {
  const ChatEvent(this.kind, {this.threadId, this.messageId, this.failure});

  final ChatEventKind kind;
  final String? threadId;
  final String? messageId;
  final ChatFailure? failure;
}
