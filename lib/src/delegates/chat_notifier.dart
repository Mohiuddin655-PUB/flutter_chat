import '../models/chat_push.dart';
import '../models/inbox_entry.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';

/// The phone's notifications and background work. Each does nothing unless the app gives its own.
abstract class ChatNotifier {
  /// For subclasses.
  const ChatNotifier();

  /// [count] messages wait to go (0: none): the app may show an uploads notification.
  Future<void> waiting(int count) async {}

  /// Something waits to go: the app may set a job that sends it when the app is gone.
  Future<void> schedule() async {}

  /// The messages with files on their way ([items]) and how far each is ([progress], 0 to 1, by message id), each time
  /// it changes (none: nothing uploads): the app may show it.
  Future<void> uploading(List<OutboxItem> items, Map<String, double> progress) async {}

  /// Whether the app lets [message]'s push show at all (its own settings, someone it blocked by the sender): asked
  /// before anyone is looked up, so a push that won't show asks nothing more.
  Future<bool> allows(Message message) async => true;

  /// A push's message to show (Messaging.i.push decided it should: not the chat the user looks at, not muted, not
  /// their own, not an event, not someone blocked, and [allows] said yes).
  Future<void> show(ChatNotice notice) async {}

  /// A message came into a chat the user isn't looking at; [muted] when they muted it.
  Future<void> received(Message message, InboxEntry? row, {required bool muted}) async {}
}
