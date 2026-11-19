import 'dart:async';

import '../models/chat_event.dart';
import '../models/message.dart';
import '../models/message_content.dart';

/// A step every message and event passes, in the order the app gives them; each method does nothing unless
/// overridden.
abstract class ChatMiddleware {
  /// For subclasses.
  const ChatMiddleware();

  /// Before [content] goes to [threadId]: it as it is, changed, or null to stop it (it is not sent).
  FutureOr<MessageContent?> beforeSend(String threadId, MessageContent content) => content;

  /// Before a message that came is kept and shown: it as it is, changed, or null to leave it out.
  Message? onReceive(Message message) => message;

  /// Whether the others may see what the user read (read receipts).
  bool receipts(String threadId) => true;

  /// Something went wrong in [where]; the call that met it gave a failure.
  void onError(Object error, StackTrace stack, String where) {}

  /// Something happened (for analytics and sounds).
  void onEvent(ChatEvent event) {}
}
