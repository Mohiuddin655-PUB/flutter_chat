import '../ids.dart';
import 'chat_thread.dart';

/// One row of a user's inbox: the chat, who it is with ([partner], a thread's) or its [title] (a group's), its last
/// message ([seq], [at], [from], [preview], [lastKind], [lastFiles]), how far the user read ([readSeq]) and how far the others saw the user's
/// ([seenSeq]), how many the user hasn't seen ([unread]), whether it is [closed], and when it last changed in any way
/// ([updated]; null on a row no newer app or server wrote since it began to be kept). An event (an edit, an unsend, a
/// reaction) moves [seq] but not the last shown message ([lastSeq]); a reaction to that message is kept as [react] and
/// [reactFrom] until the next message. [hiddenSeq] is a message the user deleted for themselves, written on their row
/// alone, so every phone of theirs can say so when it is the last shown one. Both are trusted only while the row's lastAt is its [at] (written together): a
/// message from an app that doesn't keep them moves [at] alone, and the row goes back to [seq].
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
    this.lastSeq = 0,
    this.react = '',
    this.reactFrom = '',
    this.from = '',
    this.preview = '',
    this.lastKind = '',
    this.lastFiles = 0,
    this.unread = 0,
    this.closed = false,
    this.updated,
    this.hiddenSeq = 0,
    this.clearedSeq = 0,
  });

  /// When the row last changed in any way (the server's time): a phone reads only the rows changed since it last did.
  final DateTime? updated;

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

  /// The last shown message's seq (events after it don't move it); 0 on a row written before it was kept.
  final int lastSeq;

  /// The emoji someone put on the last shown message, empty when none.
  final String react;

  /// Who put [react] there.
  final String reactFrom;

  /// A message the user deleted for themselves (a seq); 0 when none was written.
  final int hiddenSeq;

  /// The user deleted the chat for themselves up to here (a seq): its messages up to it are gone for them alone, and
  /// the row isn't shown until a newer one comes; 0 when never.
  final int clearedSeq;

  /// Deleted for the user, with nothing newer since.
  bool get cleared => clearedSeq > 0 && clearedSeq >= seq;

  /// The last shown message is one the user deleted for themselves.
  bool get lastHidden => hiddenSeq > 0 && hiddenSeq == shownSeq;

  /// The last shown message's seq: [lastSeq], or [seq] on a row that doesn't keep it.
  int get shownSeq => lastSeq > 0 ? lastSeq : seq;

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
  bool seenBy(String me) => from == me && seenSeq >= shownSeq && shownSeq > 0;

  /// The same row with what is given changed.
  InboxEntry copyWith({int? unread, int? readSeq, int? seenSeq, bool? closed, DateTime? updated, int? clearedSeq}) => InboxEntry(
    threadId: threadId,
    kind: kind,
    at: at,
    partner: partner,
    title: title,
    seq: seq,
    readSeq: readSeq ?? this.readSeq,
    seenSeq: seenSeq ?? this.seenSeq,
    lastSeq: lastSeq,
    react: react,
    reactFrom: reactFrom,
    from: from,
    preview: preview,
    lastKind: lastKind,
    lastFiles: lastFiles,
    unread: unread ?? this.unread,
    closed: closed ?? this.closed,
    updated: updated ?? this.updated,
    hiddenSeq: hiddenSeq,
    clearedSeq: clearedSeq ?? this.clearedSeq,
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
      other.lastSeq == lastSeq &&
      other.react == react &&
      other.reactFrom == reactFrom &&
      other.from == from &&
      other.preview == preview &&
      other.lastKind == lastKind &&
      other.lastFiles == lastFiles &&
      other.unread == unread &&
      other.closed == closed &&
      other.updated == updated &&
      other.hiddenSeq == hiddenSeq &&
      other.clearedSeq == clearedSeq;

  @override
  int get hashCode => Object.hash(
    threadId,
    kind,
    at,
    partner,
    title,
    seq,
    readSeq,
    seenSeq,
    lastSeq,
    react,
    reactFrom,
    from,
    preview,
    lastKind,
    lastFiles,
    unread,
    closed,
    updated,
    hiddenSeq,
    clearedSeq,
  );

  /// As the server keeps it (its thread is the key).
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'at': at.millisecondsSinceEpoch,
    'partner': ?partner,
    if (title.isNotEmpty) 'title': title,
    'seq': seq,
    'readSeq': readSeq,
    'seenSeq': seenSeq,
    if (lastSeq > 0) 'lastSeq': lastSeq,
    if (react.isNotEmpty) 'react': react,
    if (lastSeq > 0 || react.isNotEmpty) 'lastAt': at.millisecondsSinceEpoch,
    if (reactFrom.isNotEmpty) 'reactFrom': reactFrom,
    'from': from,
    'preview': preview,
    if (lastKind.isNotEmpty) 'lastKind': lastKind,
    if (lastFiles > 0) 'lastFiles': lastFiles,
    'unread': unread,
    'closed': closed,
    'updated': ?updated?.millisecondsSinceEpoch,
    if (hiddenSeq > 0) 'hiddenSeq': hiddenSeq,
    if (clearedSeq > 0) 'clearedSeq': clearedSeq,
  };

  /// [value] as [me]'s row for [threadId]; null when anything isn't right ([previewLength] at most).
  static InboxEntry? parse(String me, String threadId, Object? value, {required int previewLength}) {
    if (!ChatIds.valid(threadId) || value is! Map) return null;
    final kind = ChatKind.values.asNameMap()[value['kind']], at = value['at'], partner = value['partner'];
    final title = value['title'] ?? '', from = value['from'] ?? '', preview = value['preview'] ?? '';
    final seq = value['seq'] ?? 0, readSeq = value['readSeq'] ?? 0, seenSeq = value['seenSeq'] ?? 0;
    final unread = value['unread'] ?? 0, closed = value['closed'] ?? false;
    final lastKind = value['lastKind'] ?? '', lastFiles = value['lastFiles'] ?? 0, updated = value['updated'];
    final lastSeq = value['lastSeq'] ?? 0, react = value['react'] ?? '', reactFrom = value['reactFrom'] ?? '';
    final tied = value['lastAt'] == at, hiddenSeq = value['hiddenSeq'], clearedSeq = value['clearedSeq'];
    if (kind == null || at is! int || title is! String || from is! String || preview is! String) return null;
    if (kind == ChatKind.thread && (!ChatIds.valid(partner) || partner == me)) return null;
    if (seq is! int || readSeq is! int || seenSeq is! int || unread is! int || unread < 0 || closed is! bool) return null;
    if (preview.length > previewLength || lastKind is! String || lastFiles is! int) return null;
    // A reaction that isn't right is only left out: the row still shows.
    final reacted = tied && react is String && reactFrom is String && react.length <= 16 && (reactFrom.isEmpty || ChatIds.valid(reactFrom));
    return InboxEntry(
      threadId: threadId,
      kind: kind,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      partner: kind == ChatKind.thread ? partner as String : null,
      title: title,
      seq: seq,
      readSeq: readSeq,
      seenSeq: seenSeq,
      lastSeq: tied && lastSeq is int && lastSeq > 0 && lastSeq <= seq ? lastSeq : 0,
      react: reacted ? react : '',
      reactFrom: reacted ? reactFrom : '',
      from: from,
      preview: preview,
      lastKind: lastKind,
      lastFiles: lastFiles,
      // Read up to the last message (the user replied, or read it): nothing is unread, whatever an older write left.
      unread: readSeq >= seq ? 0 : unread,
      closed: closed,
      updated: updated is int ? DateTime.fromMillisecondsSinceEpoch(updated) : null,
      hiddenSeq: hiddenSeq is int && hiddenSeq > 0 && hiddenSeq <= seq ? hiddenSeq : 0,
      clearedSeq: clearedSeq is int && clearedSeq > 0 && clearedSeq <= seq ? clearedSeq : 0,
    );
  }
}
