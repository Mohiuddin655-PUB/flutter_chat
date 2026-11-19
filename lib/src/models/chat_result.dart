import 'chat_failure.dart';

/// What a call gave: [ChatOk] with its value, or [ChatFailed] with why. Nothing throws to the app.
sealed class ChatResult<T> {
  const ChatResult();

  /// Whether it worked.
  bool get ok => this is ChatOk<T>;

  /// The value, or null when it failed.
  T? get value => switch (this) {
    ChatOk<T>(:final value) => value,
    ChatFailed<T>() => null,
  };

  /// Why it failed, or null when it went.
  ChatFailure? get failure => switch (this) {
    ChatOk<T>() => null,
    ChatFailed<T>(:final failure) => failure,
  };
}

/// It worked: [value].
final class ChatOk<T> extends ChatResult<T> {
  /// Worked, giving [value].
  const ChatOk(this.value);

  @override
  final T value;
}

/// It didn't: [failure] says why.
final class ChatFailed<T> extends ChatResult<T> {
  /// Didn't work, for [failure].
  const ChatFailed(this.failure);

  @override
  final ChatFailure failure;
}
