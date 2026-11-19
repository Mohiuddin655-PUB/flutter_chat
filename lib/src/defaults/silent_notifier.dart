import '../delegates/chat_notifier.dart';

/// No notifications and no background job: the default [ChatNotifier].
class SilentNotifier extends ChatNotifier {
  /// Tells nothing.
  const SilentNotifier();
}
