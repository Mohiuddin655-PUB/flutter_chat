import '../models/inbox_entry.dart';
import '../models/message.dart';

/// The phone's notifications and background work. Each does nothing unless the app gives its own.
abstract class ChatNotifier {
  const ChatNotifier();

  /// [count] messages wait to go (0: none): the app may show an uploads notification.
  Future<void> waiting(int count) async {}

  /// Something waits to go: the app may set a job that sends it when the app is gone.
  Future<void> schedule() async {}

  /// A message came into a chat the user isn't looking at; [muted] when they muted it.
  Future<void> received(Message message, InboxEntry? row, {required bool muted}) async {}
}
