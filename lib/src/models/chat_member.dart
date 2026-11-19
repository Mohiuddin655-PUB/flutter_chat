import '../ids.dart';

/// What a member may do.
enum MemberRole {
  /// Made the group: may do everything.
  owner,

  /// May add and take out members.
  admin,

  /// May write.
  member,
}

/// One member of a chat: who, their role, and when they joined.
class ChatMember {
  /// Member [id] with [role], in since [joinedAt].
  const ChatMember({required this.id, required this.role, required this.joinedAt});

  /// Their user id.
  final String id;
  /// What they may do.
  final MemberRole role;
  /// When they joined.
  final DateTime joinedAt;

  /// As the server keeps it (its id is the key).
  Map<String, Object?> toJson() => {'role': role.name, 'at': joinedAt.millisecondsSinceEpoch};

  /// [value] as member [id]; null when anything isn't right.
  static ChatMember? parse(String id, Object? value) {
    if (!ChatIds.valid(id) || value is! Map) return null;
    final role = MemberRole.values.asNameMap()[value['role']], at = value['at'];
    if (role == null || at is! int) return null;
    return ChatMember(id: id, role: role, joinedAt: DateTime.fromMillisecondsSinceEpoch(at));
  }
}
