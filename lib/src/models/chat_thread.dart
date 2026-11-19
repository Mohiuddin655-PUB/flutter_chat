import '../ids.dart';

/// A chat of two people ([thread]), or of any number with an owner ([group]).
enum ChatKind { thread, group }

/// A chat as the server keeps it: its members, its owner (a group's), its title, when it was made, whether it is
/// closed, and its last message's place ([seq]).
class ChatThread {
  const ChatThread({
    required this.id,
    required this.kind,
    required this.members,
    required this.at,
    this.owner,
    this.title = '',
    this.closed = false,
    this.seq = 0,
  });

  final String id;
  final ChatKind kind;

  /// Its members' ids, the smaller first.
  final List<String> members;
  final DateTime at;
  final String? owner;
  final String title;
  final bool closed;
  final int seq;

  /// In a thread, the member who isn't [me].
  String? partnerOf(String me) => kind == ChatKind.thread ? members.firstWhere((m) => m != me, orElse: () => '') : null;

  ChatThread copyWith({List<String>? members, bool? closed, int? seq, String? owner}) => ChatThread(
    id: id,
    kind: kind,
    members: members ?? this.members,
    at: at,
    owner: owner ?? this.owner,
    title: title,
    closed: closed ?? this.closed,
    seq: seq ?? this.seq,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'members': members,
    'at': at.millisecondsSinceEpoch,
    'owner': ?owner,
    if (title.isNotEmpty) 'title': title,
    'closed': closed,
    'seq': seq,
  };

  /// [value] as the thread [id]; null when anything isn't right.
  static ChatThread? parse(String id, Object? value) {
    if (!ChatIds.valid(id) || value is! Map) return null;
    final kind = ChatKind.values.asNameMap()[value['kind']], members = value['members'], at = value['at'];
    final owner = value['owner'], title = value['title'] ?? '', closed = value['closed'] ?? false, seq = value['seq'] ?? 0;
    if (kind == null || members is! List || members.any((m) => !ChatIds.valid(m)) || at is! int) return null;
    if ((owner != null && owner is! String) || title is! String || closed is! bool || seq is! int || seq < 0) return null;
    if (kind == ChatKind.thread && members.length != 2) return null;
    return ChatThread(
      id: id,
      kind: kind,
      members: [...members.cast<String>()]..sort(),
      at: DateTime.fromMillisecondsSinceEpoch(at),
      owner: owner as String?,
      title: title,
      closed: closed,
      seq: seq,
    );
  }
}
