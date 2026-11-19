import 'dart:async';

import 'package:flutter/foundation.dart';

import '../delegates/chat_remote.dart';
import '../models/chat_live.dart';
import 'guard.dart';
import 'session.dart';

/// An open chat's passing state: every member's receipt, who else is typing, and the user's own typing (said at
/// most every 3 s, and stopped 5 s after the last key).
class ChatLive {
  /// Receipts and typing of one chat, on the remote it is in.
  ChatLive(this._s, this._id, this._remote);

  final ChatSession _s;
  final String _id;
  final ChatRemote Function() _remote;

  /// Every member's receipt, as it changes.
  final receipts = ValueNotifier<Map<String, ChatReceipt>>(const {});
  /// Who else is typing now.
  final typing = ValueNotifier<Set<String>>(const {});

  static const _say = Duration(seconds: 3);
  static const _stop = Duration(seconds: 5);

  final _subs = <StreamSubscription<Object?>>[];
  DateTime? _said;
  Timer? _quiet;

  /// Listens to the receipts and typing (the chat was opened).
  void start() {
    stop();
    _subs
      ..add(_remote().watchReceipts(_id).listen((r) => receipts.value = r, onError: _error))
      ..add(_remote().watchTyping(_id).listen((t) => typing.value = {...t}..remove(_s.uid), onError: _error));
  }

  /// Stops listening, and says the user stopped typing.
  void stop() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    if (_said != null) unawaited(_type(false));
  }

  /// The user typed: the others see it until 5 s after the last key.
  void typed() {
    _quiet?.cancel();
    _quiet = Timer(_stop, () => unawaited(_type(false)));
    final said = _said;
    if (said != null && DateTime.now().difference(said) < _say) return;
    unawaited(_type(true));
  }

  Future<void> _type(bool on) async {
    _said = on ? DateTime.now() : null;
    if (!on) _quiet?.cancel();
    await guard<void>(_s.config, 'typing', () => _remote().typing(_s.uid, _id, on: on));
  }

  /// Everything up to [seq] is on this phone.
  void delivered(int seq) => unawaited(guard<void>(_s.config, 'deliver', () => _remote().deliver(_s.uid, _id, seq)));

  void _error(Object error, StackTrace stack) => tell(_s.config, error, stack, 'chat live');
}
