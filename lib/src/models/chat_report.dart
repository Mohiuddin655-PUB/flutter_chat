/// A report the user sends: about a whole chat ([ChatReport]) or one message in it ([MessageReport]); [reasons] are
/// the app's own codes, [note] the user's words.
sealed class ChatReportBase {
  const ChatReportBase({required this.threadId, required this.reasons, this.note = ''});

  final String threadId;
  final List<String> reasons;
  final String note;

  Map<String, Object?> toJson();
}

final class ChatReport extends ChatReportBase {
  const ChatReport({required super.threadId, required super.reasons, super.note});

  @override
  Map<String, Object?> toJson() => {'kind': 'chat', 'threadId': threadId, 'reasons': reasons, if (note.isNotEmpty) 'note': note};
}

final class MessageReport extends ChatReportBase {
  const MessageReport({required super.threadId, required this.messageId, required super.reasons, super.note});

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
