import '../limits.dart';
import 'message.dart';

/// A message waiting to go: the message as it will be kept (its files on this phone until they are up), the members
/// it goes to, which files are up, and how many tries it has had.
class OutboxItem {
  const OutboxItem({required this.message, required this.members, this.up = const {}, this.tries = 0});

  final Message message;
  final List<String> members;
  final Set<int> up;
  final int tries;

  String get id => message.id;

  OutboxItem copyWith({Message? message, Set<int>? up, int? tries}) =>
      OutboxItem(message: message ?? this.message, members: members, up: up ?? this.up, tries: tries ?? this.tries);

  Map<String, Object?> toJson() => {
    'threadId': message.threadId,
    'members': members,
    'message': message.toJson(local: true),
    'up': [...up],
    'tries': tries,
  };

  /// [value] as this phone kept it; null when anything isn't right.
  static OutboxItem? parse(Object? value, ChatLimits limits) {
    if (value is! Map) return null;
    final threadId = value['threadId'], members = value['members'], up = value['up'], tries = value['tries'] ?? 0;
    if (threadId is! String || members is! List || members.any((m) => m is! String) || tries is! int) return null;
    final ids = members.cast<String>();
    final message = Message.parse(value['message'], threadId: threadId, members: ids, limits: limits, local: true);
    if (message == null) return null;
    return OutboxItem(
      message: message.copyWith(status: MessageStatus.sending),
      members: ids,
      up: {if (up is List) ...up.whereType<int>()},
      tries: tries,
    );
  }
}
