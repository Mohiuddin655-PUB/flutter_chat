import 'chat_remote.dart';

/// Chats that aren't on the app's server (an AI character's, a live chat's): the threads it [owns] go to its own
/// [remote], and its inbox rows are merged into the user's inbox.
abstract class ChatExtension {
  const ChatExtension();

  bool owns(String threadId);

  ChatRemote get remote;
}
