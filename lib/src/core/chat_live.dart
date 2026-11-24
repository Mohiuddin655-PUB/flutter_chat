import 'dart:async';

import 'package:flutter/foundation.dart';

import '../delegates/chat_remote.dart';
import '../models/chat_live.dart';
import 'guard.dart';
import 'session.dart';

/// An open chat's passing state: every member's receipt.
class ChatLive {
  /// Receipts of one chat, on the remote it is in.
  ChatLive(this._s, this._id, this._remote);

  final ChatSession _s;
  final String _id;
  final ChatRemote Function() _remote;

  /// Every member's receipt, as it changes.
  final receipts = ValueNotifier<Map<String, ChatReceipt>>(const {});

  final _subs = <StreamSubscription<Object?>>[];

  /// Listens to the receipts (the chat was opened).
  void start() {
    stop();
    _subs.add(_remote().watchReceipts(_id).listen((r) => receipts.value = r, onError: _error));
  }

  /// Stops listening.
  void stop() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
  }

  /// Everything up to [seq] is on this phone.
  void delivered(int seq) => unawaited(guard<void>(_s.config, 'deliver', () => _remote().deliver(_s.uid, _id, seq)));

  void _error(Object error, StackTrace stack) => tell(_s.config, error, stack, 'chat live');
}
