import 'chat_failure.dart';
import 'message.dart';

/// What a send did: the server took it ([SendDone]), it waits to go ([SendQueued]: offline, or its files are going
/// up), the server said no ([SendRefused]), or it wasn't sent at all ([SendInvalid]: empty, too long, the middleware
/// stopped it).
sealed class SendResult {
  const SendResult();
}

final class SendDone extends SendResult {
  const SendDone(this.message);
  final Message message;
}

final class SendQueued extends SendResult {
  const SendQueued(this.message);
  final Message message;
}

final class SendRefused extends SendResult {
  const SendRefused(this.message, this.failure);
  final Message message;
  final ChatFailure failure;
}

final class SendInvalid extends SendResult {
  const SendInvalid(this.failure);
  final ChatFailure failure;
}
