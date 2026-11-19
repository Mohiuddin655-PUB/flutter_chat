/// A report the user sends: about a whole chat ([ChatReport]) or one message in it ([MessageReport]); [reasons] are
/// the app's own codes, [note] the user's words.
sealed class ChatReportBase {
  const ChatReportBase({required this.threadId, required this.reasons, this.note = ''});

  /// The chat reported (or the one the message is in).
  final String threadId;
  /// The app's own reason codes.
  final List<String> reasons;
  /// The user's words.
  final String note;

  /// As the reports' server keeps it.
  Map<String, Object?> toJson();
}

/// A whole chat reported.
final class ChatReport extends ChatReportBase {
  /// Chat [threadId] reported for [reasons].
  const ChatReport({required super.threadId, required super.reasons, super.note});

  @override
  Map<String, Object?> toJson() => {'kind': 'chat', 'threadId': threadId, 'reasons': reasons, if (note.isNotEmpty) 'note': note};
}

/// One message reported.
final class MessageReport extends ChatReportBase {
  /// Message [messageId] of [threadId] reported for [reasons].
  const MessageReport({required super.threadId, required this.messageId, required super.reasons, super.note});

  /// The message reported.
  final String messageId;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'message',
    'threadId': threadId,
    'messageId': messageId,
    'reasons': reasons,
    if (note.isNotEmpty) 'note': note,
  };
}
