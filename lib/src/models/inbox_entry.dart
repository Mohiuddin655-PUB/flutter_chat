import '../ids.dart';
import 'chat_thread.dart';

/// One row of a user's inbox: the chat, who it is with ([partner], a thread's) or its [title] (a group's), its last
/// message ([seq], [at], [from], [preview], [lastKind], [lastFiles]), how far the user read ([readSeq]) and how far the others saw the user's
/// ([seenSeq]), how many the user hasn't seen ([unread]), and whether it is [closed].
class InboxEntry {
  /// Chat [threadId]'s row.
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
    this.lastKind = '',
    this.lastFiles = 0,
    this.unread = 0,
    this.closed = false,
  });

  /// The chat.
  final String threadId;

  /// A thread or a group.
  final ChatKind kind;

  /// When its last message came.
  final DateTime at;

  /// The other person, in a thread.
  final String? partner;

  /// A group's name.
  final String title;

  /// Its last message's seq.
  final int seq;

  /// How far the user read (a seq).
  final int readSeq;

  /// How far the others saw the user's messages (a seq).
  final int seenSeq;

  /// Who sent the last message.
  final String from;

  /// The last message, short (empty for a disappearing one).
  final String preview;

  /// The last message's kind, as the app names it (a photo, a voice message, a link…); empty: a text, or not said.
  final String lastKind;

  /// How many files the last message has (its photos).
  final int lastFiles;

  /// Messages the user hasn't read.
  final int unread;

  /// Closed: nothing can be written in it again.
  final bool closed;

  /// The user's last message has been seen by the others.
  bool seenBy(String me) => from == me && seenSeq >= seq && seq > 0;

  /// The same row with what is given changed.
  InboxEntry copyWith({int? unread, int? readSeq, int? seenSeq, bool? closed}) => InboxEntry(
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
    lastKind: lastKind,
    lastFiles: lastFiles,
    unread: unread ?? this.unread,
    closed: closed ?? this.closed,
  );

  /// The same row: every field alike (a snapshot that didn't change it).
  @override
  bool operator ==(Object other) =>
      other is InboxEntry &&
      other.threadId == threadId &&
      other.kind == kind &&
      other.at == at &&
      other.partner == partner &&
      other.title == title &&
      other.seq == seq &&
      other.readSeq == readSeq &&
      other.seenSeq == seenSeq &&
      other.from == from &&
      other.preview == preview &&
      other.lastKind == lastKind &&
      other.lastFiles == lastFiles &&
      other.unread == unread &&
      other.closed == closed;

  @override
  int get hashCode => Object.hash(threadId, kind, at, partner, title, seq, readSeq, seenSeq, from, preview, lastKind, lastFiles, unread, closed);

  /// As the server keeps it (its thread is the key).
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
    if (lastKind.isNotEmpty) 'lastKind': lastKind,
    if (lastFiles > 0) 'lastFiles': lastFiles,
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
    final lastKind = value['lastKind'] ?? '', lastFiles = value['lastFiles'] ?? 0;
    if (kind == null || at is! int || title is! String || from is! String || preview is! String) return null;
    if (kind == ChatKind.thread && (!ChatIds.valid(partner) || partner == me)) return null;
    if (seq is! int || readSeq is! int || seenSeq is! int || unread is! int || unread < 0 || closed is! bool) return null;
    if (preview.length > previewLength || lastKind is! String || lastFiles is! int) return null;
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
      lastKind: lastKind,
      lastFiles: lastFiles,
      unread: unread,
      closed: closed,
    );
  }
}
