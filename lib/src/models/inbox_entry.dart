import '../ids.dart';
import 'chat_person.dart';
import 'chat_thread.dart';

/// One row of a user's inbox: the chat, who it is with ([partner], a thread's) or its [title] (a group's), its last
/// message ([seq], [at], [from], [preview]), how far the user read ([readSeq]) and how far the others saw the user's
/// ([seenSeq]), how many the user hasn't seen ([unread]), and whether it is [closed].
class InboxEntry {
  const InboxEntry({
    required this.threadId,
    required this.kind,
    required this.at,
    this.partner,
    this.title = '',
    this.seq = 0,
    this.readSeq = 0,
    this.seenSeq = 0,
    this.from = '',
    this.preview = '',
    this.unread = 0,
    this.closed = false,
    this.person,
  });

  final String threadId;
  final ChatKind kind;
  final DateTime at;
  final String? partner;
  final String title;
  final int seq;
  final int readSeq;
  final int seenSeq;
  final String from;
  final String preview;
  final int unread;
  final bool closed;

  /// Its partner as the app's ChatPeople tells (never kept: the inbox adds it).
  final ChatPerson? person;

  /// The user's last message has been seen by the others.
  bool seenBy(String me) => from == me && seenSeq >= seq && seq > 0;

  InboxEntry copyWith({int? unread, int? readSeq, int? seenSeq, bool? closed, ChatPerson? person}) => InboxEntry(
    threadId: threadId,
    kind: kind,
    at: at,
    partner: partner,
    title: title,
    seq: seq,
    readSeq: readSeq ?? this.readSeq,
    seenSeq: seenSeq ?? this.seenSeq,
    from: from,
    preview: preview,
    unread: unread ?? this.unread,
    closed: closed ?? this.closed,
    person: person ?? this.person,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'at': at.millisecondsSinceEpoch,
    'partner': ?partner,
    if (title.isNotEmpty) 'title': title,
    'seq': seq,
    'readSeq': readSeq,
    'seenSeq': seenSeq,
    'from': from,
    'preview': preview,
    'unread': unread,
    'closed': closed,
  };

  /// [value] as [me]'s row for [threadId]; null when anything isn't right ([previewLength] at most).
  static InboxEntry? parse(String me, String threadId, Object? value, {required int previewLength}) {
    if (!ChatIds.valid(threadId) || value is! Map) return null;
    final kind = ChatKind.values.asNameMap()[value['kind']], at = value['at'], partner = value['partner'];
    final title = value['title'] ?? '', from = value['from'] ?? '', preview = value['preview'] ?? '';
    final seq = value['seq'] ?? 0, readSeq = value['readSeq'] ?? 0, seenSeq = value['seenSeq'] ?? 0;
    final unread = value['unread'] ?? 0, closed = value['closed'] ?? false;
    if (kind == null || at is! int || title is! String || from is! String || preview is! String) return null;
    if (kind == ChatKind.thread && (!ChatIds.valid(partner) || partner == me)) return null;
    if (seq is! int || readSeq is! int || seenSeq is! int || unread is! int || unread < 0 || closed is! bool) return null;
    if (preview.length > previewLength) return null;
    return InboxEntry(
      threadId: threadId,
      kind: kind,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      partner: kind == ChatKind.thread ? partner as String : null,
      title: title,
      seq: seq,
      readSeq: readSeq,
      seenSeq: seenSeq,
      from: from,
      preview: preview,
      unread: unread,
      closed: closed,
    );
  }
}
