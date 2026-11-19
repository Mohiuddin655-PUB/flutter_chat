/// How far one member has the chat ([delivered]: on their phone) and has looked at it ([seen]), as seqs.
class ChatReceipt {
  /// Up to [delivered] on their phone, up to [seen] looked at.
  const ChatReceipt({this.delivered = 0, this.seen = 0});

  /// The last seq on their phone.
  final int delivered;
  /// The last seq they looked at.
  final int seen;
}

/// Whether someone is here now, and when they last were.
class ChatPresence {
  /// Here now ([online]), or last here at [lastSeen].
  const ChatPresence({this.online = false, this.lastSeen});

  /// Here now.
  final bool online;
  /// When they last were here, when known.
  final DateTime? lastSeen;
}
