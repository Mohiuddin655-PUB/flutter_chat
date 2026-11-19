import 'dart:async';

import '../config.dart';
import '../models/chat_event.dart';
import '../models/message.dart';
import '../models/message_content.dart';
import 'guard.dart';

/// One signed-in account's shared parts: who, the config, and the middleware's steps and events.
class ChatSession {
  ChatSession(this.uid, this.config, this._events);

  final String uid;
  final MessagingConfig config;
  final StreamController<ChatEvent> _events;
  bool ended = false;

  void emit(ChatEvent event) {
    if (ended) return;
    if (!_events.isClosed) _events.add(event);
    for (final m in config.middleware) {
      try {
        m.onEvent(event);
      } catch (error, stack) {
        tell(config, error, stack, 'event');
      }
    }
  }

  /// Whether every middleware lets the others see what the user read in [threadId].
  bool receipts(String threadId) => config.middleware.every((m) => m.receipts(threadId));

  /// [message] opened (when sealed and the cipher can), then through every middleware's onReceive; null when one
  /// left it out.
  Future<Message?> receive(Message message) async => received(await unseal(message));

  Future<Message> unseal(Message message) async {
    final content = message.content, cipher = config.cipher;
    if (content is! SealedMessage || cipher == null) return message;
    try {
      final opened = await cipher.open(message.threadId, content);
      return opened == null ? message : message.copyWith(content: opened);
    } catch (error, stack) {
      tell(config, error, stack, 'unseal');
      return message;
    }
  }

  /// [message] as the server gets it: sealed when the cipher covers its chat.
  Future<Message> seal(Message message, List<String> members) async {
    final cipher = config.cipher;
    if (cipher == null || !cipher.covers(message.threadId) || message.content is SealedMessage) return message;
    return message.copyWith(content: await cipher.seal(message.threadId, members, message.content));
  }

  /// [message] through every middleware's onReceive; null when one left it out.
  Message? received(Message message) {
    Message? m = message;
    for (final step in config.middleware) {
      if (m == null) return null;
      try {
        m = step.onReceive(m);
      } catch (error, stack) {
        tell(config, error, stack, 'receive');
      }
    }
    return m;
  }

  /// [content] through every middleware's beforeSend; null when one stopped it.
  Future<MessageContent?> beforeSend(String threadId, MessageContent content) async {
    MessageContent? c = content;
    for (final step in config.middleware) {
      if (c == null) return null;
      try {
        c = await step.beforeSend(threadId, c);
      } catch (error, stack) {
        tell(config, error, stack, 'send');
        return null;
      }
    }
    return c;
  }
}
