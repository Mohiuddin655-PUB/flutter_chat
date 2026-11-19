import '../ids.dart';

enum MemberRole { owner, admin, member }

/// One member of a chat: who, their role, and when they joined.
class ChatMember {
  const ChatMember({required this.id, required this.role, required this.joinedAt});

  final String id;
  final MemberRole role;
  final DateTime joinedAt;

  Map<String, Object?> toJson() => {'role': role.name, 'at': joinedAt.millisecondsSinceEpoch};

  static ChatMember? parse(String id, Object? value) {
    if (!ChatIds.valid(id) || value is! Map) return null;
    final role = MemberRole.values.asNameMap()[value['role']], at = value['at'];
    if (role == null || at is! int) return null;
    return ChatMember(id: id, role: role, joinedAt: DateTime.fromMillisecondsSinceEpoch(at));
  }
}
