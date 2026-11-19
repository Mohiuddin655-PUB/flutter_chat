import '../limits.dart';
import 'chat_failure.dart';
import 'message.dart';

/// A message waiting to go: the message as it will be kept (its files on this phone until they are up), the members
/// it goes to, which files are up, how many tries it has had, and why the server refused it ([failure]: it waits
/// for a retry, never goes by itself).
class OutboxItem {
  const OutboxItem({required this.message, required this.members, this.up = const {}, this.tries = 0, this.failure});

  final Message message;
  final List<String> members;
  final Set<int> up;
  final int tries;
  final ChatFailure? failure;

  String get id => message.id;

  bool get waiting => failure == null;

  OutboxItem copyWith({Message? message, Set<int>? up, int? tries, ChatFailure? failure, bool retry = false}) => OutboxItem(
    message: message ?? this.message,
    members: members,
    up: up ?? this.up,
    tries: retry ? 0 : tries ?? this.tries,
    failure: retry ? null : failure ?? this.failure,
  );

  Map<String, Object?> toJson() => {
    'threadId': message.threadId,
    'members': members,
    'message': message.toJson(local: true),
    'up': [...up],
    'tries': tries,
    'failure': ?failure?.name,
  };

  /// [value] as this phone kept it; null when anything isn't right.
  static OutboxItem? parse(Object? value, ChatLimits limits) {
    if (value is! Map) return null;
    final threadId = value['threadId'], members = value['members'], up = value['up'], tries = value['tries'] ?? 0;
    if (threadId is! String || members is! List || members.any((m) => m is! String) || tries is! int) return null;
    final ids = members.cast<String>();
    final message = Message.parse(value['message'], threadId: threadId, members: ids, limits: limits, local: true);
    if (message == null) return null;
    final failure = ChatFailure.values.asNameMap()[value['failure']];
    return OutboxItem(
      message: message.copyWith(status: failure == null ? MessageStatus.sending : MessageStatus.failed),
      failure: failure,
      members: ids,
      up: {if (up is List) ...up.whereType<int>()},
      tries: tries,
    );
  }
}
