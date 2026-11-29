import 'dart:async';

import '../config.dart';
import '../models/chat_failure.dart';
import '../models/chat_result.dart';

/// [call] to a delegate within the config's timeout; a timeout is [ChatFailure.unreachable], anything thrown is told
/// to the middleware ([where]) and is [ChatFailure.unknown]. Nothing throws past here.
Future<ChatResult<T>> guard<T>(MessagingConfig config, String where, Future<ChatResult<T>> Function() call, {Duration? timeout}) async {
  try {
    return await call().timeout(timeout ?? config.limits.timeout);
  } on TimeoutException {
    return const ChatFailed(ChatFailure.unreachable);
  } on Object catch (error, stack) {
    tell(config, error, stack, where);
    return const ChatFailed(ChatFailure.unknown);
  }
}

/// [call] for its side effects only, any failure told to the middleware ([where]).
Future<void> quietly(MessagingConfig config, String where, Future<void> Function() call) async {
  try {
    await call().timeout(config.limits.timeout);
  } on Object catch (error, stack) {
    tell(config, error, stack, where);
  }
}

/// What [call] reads from this phone's store, or [fallback] when it fails (told to the middleware, [where]): a store
/// that breaks never stops a login or a chat; the server is the truth.
Future<T> kept<T>(MessagingConfig config, String where, Future<T> Function() call, T fallback) async {
  try {
    return await call().timeout(config.limits.timeout);
  } on Object catch (error, stack) {
    tell(config, error, stack, where);
    return fallback;
  }
}

/// [error] at [where] told to the middleware's onError.
void tell(MessagingConfig config, Object error, StackTrace stack, String where) {
  for (final m in config.middleware) {
    try {
      m.onError(error, stack, where);
    } on Object catch (_) {
      // A middleware's own failure never stops the chat.
    }
  }
}
