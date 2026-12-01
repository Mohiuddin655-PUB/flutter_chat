/// How the app shows a chat's page: the package draws no screens, so [Messaging.open] and [Messaging.close] ask this.
/// Given to [MessagingConfig.screens].
abstract interface class ChatScreens {
  /// Chat [threadId]'s page shown over whatever shows (already shown: brought to the front); completes once it has gone.
  Future<void> show(String threadId);

  /// Chat [threadId]'s page gone, back to the page under it; nothing when it isn't shown.
  void hide(String threadId);
}
