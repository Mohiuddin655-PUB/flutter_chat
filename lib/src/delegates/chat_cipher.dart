import '../models/message_content.dart';

/// End-to-end encryption, the app's own (its keys, its scheme): a message is sealed just before it goes to the
/// server and opened as soon as it comes, so the server keeps only [SealedMessage]s; the phone keeps them open.
abstract class ChatCipher {
  /// For subclasses.
  const ChatCipher();

  /// Whether [threadId]'s messages are sealed.
  bool covers(String threadId);

  /// [content] sealed for [members] (never a [SealedMessage] itself).
  Future<SealedMessage> seal(String threadId, List<String> members, MessageContent content);

  /// [sealed] opened; null when it can't be (no key yet): it then stays sealed.
  Future<MessageContent?> open(String threadId, SealedMessage sealed);
}
