import 'chat_failure.dart';
import 'message.dart';

/// What a send did: the server took it ([SendDone]), it waits to go ([SendQueued]: offline, or its files are going
/// up), the server said no ([SendRefused]), or it wasn't sent at all ([SendInvalid]: empty, too long, the middleware
/// stopped it).
sealed class SendResult {
  const SendResult();
}

/// The server kept it.
final class SendDone extends SendResult {
  /// [message] kept, with its seq.
  const SendDone(this.message);
  /// The message as kept.
  final Message message;
}

/// It waits to go (offline, or another runner sends it).
final class SendQueued extends SendResult {
  /// [message] waiting.
  const SendQueued(this.message);
  /// The message waiting.
  final Message message;
}

/// The server said no; it stays as failed.
final class SendRefused extends SendResult {
  /// [message] refused for [failure].
  const SendRefused(this.message, this.failure);
  /// The message refused.
  final Message message;
  /// Why.
  final ChatFailure failure;
}

/// Not sent: what was given isn't right.
final class SendInvalid extends SendResult {
  /// Not sent, for [failure].
  const SendInvalid(this.failure);
  /// Why.
  final ChatFailure failure;
}
