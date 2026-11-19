import 'chat_remote.dart';

/// Chats that aren't on the app's server (an AI character's, a live chat's): the threads it [owns] go to its own
/// [remote], and its inbox rows are merged into the user's inbox.
abstract class ChatExtension {
  /// For subclasses.
  const ChatExtension();

  /// Whether chat [threadId] is this extension's.
  bool owns(String threadId);

  /// The server of this extension's chats.
  ChatRemote get remote;
}
