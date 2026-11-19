import 'config.dart';

/// The one way in: the app calls [init] once; everything else is made by the package.
class Messaging {
  Messaging._();

  static final i = Messaging._();

  MessagingConfig? _config;

  /// Whether [init] has been called.
  bool get ready => _config != null;

  /// What [init] was given; the in-memory defaults before it.
  MessagingConfig get config => _config ??= MessagingConfig();

  /// Sets the package up with [config]; a second call replaces it.
  void init(MessagingConfig config) => _config = config;
}
