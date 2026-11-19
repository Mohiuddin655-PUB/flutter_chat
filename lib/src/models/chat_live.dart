/// How far one member has the chat ([delivered]: on their phone) and has looked at it ([seen]), as seqs.
class ChatReceipt {
  const ChatReceipt({this.delivered = 0, this.seen = 0});

  final int delivered;
  final int seen;
}

/// Whether someone is here now, and when they last were.
class ChatPresence {
  const ChatPresence({this.online = false, this.lastSeen});

  final bool online;
  final DateTime? lastSeen;
}
