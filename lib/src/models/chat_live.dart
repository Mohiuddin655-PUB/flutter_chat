/// How far one member has the chat ([delivered]: on their phone) and has looked at it ([seen]), as seqs.
class ChatReceipt {
  /// Up to [delivered] on their phone, up to [seen] looked at.
  const ChatReceipt({this.delivered = 0, this.seen = 0});

  /// The last seq on their phone.
  final int delivered;
  /// The last seq they looked at.
  final int seen;
}
