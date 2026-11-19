import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_event.dart';
import '../models/chat_failure.dart';
import '../models/chat_file.dart';
import '../models/chat_result.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';
import '../models/send_result.dart';
import 'guard.dart';
import 'session.dart';

/// Every message goes out through here, in the order written: kept on the phone first, its files up, then the
/// message. Offline it waits and tries again, later less often; refused, it stays as failed until the user tries it
/// again or drops it.
class Outbox {
  Outbox(this._s);

  final ChatSession _s;

  /// What waits or failed, oldest first.
  final items = ValueNotifier<List<OutboxItem>>(const []);

  /// How far each waiting message's files are, 0 to 1.
  final progress = ValueNotifier<Map<String, double>>(const {});

  /// Each message the server took, with its seq.
  final _sent = StreamController<Message>.broadcast();
  Stream<Message> get sent => _sent.stream;

  /// Seconds before each try again while offline.
  static const _again = [2, 5, 15, 30, 60];

  final _waiters = <String, Completer<SendResult>>{};
  Timer? _timer;
  int _misses = 0;
  bool _running = false;
  bool _closed = false;

  Future<void> start() async {
    items.value = await _s.config.local.outbox(_s.uid);
    _changed();
    unawaited(_run());
  }

  /// [item] kept and sent in its turn: what its first try did.
  Future<SendResult> add(OutboxItem item) {
    final done = _waiters[item.id] = Completer<SendResult>();
    items.value = [...items.value.where((i) => i.id != item.id), item];
    unawaited(_save().then((_) => _run()));
    return done.future;
  }

  /// A failed message tried again, with the same id.
  Future<SendResult> retry(String id) {
    final done = _waiters[id] = Completer<SendResult>();
    _update(id, (i) => i.copyWith(retry: true, message: i.message.copyWith(status: MessageStatus.sending)));
    unawaited(_save().then((_) => _run()));
    return done.future;
  }

  /// A message dropped before it went: its uploads stopped and deleted.
  Future<void> cancel(String id) async {
    final item = items.value.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    items.value = [...items.value.where((i) => i.id != id)];
    _progress(id, null);
    _finish(id, const SendInvalid(ChatFailure.canceled));
    await _save();
    await quietly(_s.config, 'outbox cancel', () => _s.config.files.cancel(item.message.threadId, id));
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    for (final item in items.value) {
      _finish(item.id, SendQueued(item.message));
    }
    unawaited(_sent.close());
  }

  Future<void> _run() async {
    if (_running || _closed) return;
    _running = true;
    try {
      while (!_closed) {
        final next = items.value.where((i) => i.waiting).firstOrNull;
        if (next == null) break;
        if (!await _send(next)) {
          _later();
          break;
        }
      }
    } finally {
      _running = false;
      _changed();
    }
  }

  /// [item] up and sent; false when the server can't be reached (it waits).
  Future<bool> _send(OutboxItem item) async {
    var current = item;
    final files = [...current.message.content.files];
    for (final (n, file) in files.indexed) {
      if (current.up.contains(n)) continue;
      final put = await guard<ChatFile>(_s.config, 'outbox upload', () => _s.config.files.put(
        file,
        threadId: current.message.threadId,
        messageId: current.id,
        n: n,
        sender: _s.uid,
        members: current.members,
        progress: (done) => _progress(current.id, (n + done) / files.length),
      ));
      if (put case ChatFailed(:final failure)) return _failed(current, failure);
      files[n] = (put as ChatOk<ChatFile>).value;
      current = current.copyWith(up: {...current.up, n}, message: current.message.copyWith(content: current.message.content.withFiles(files)));
      _update(current.id, (_) => current);
      await _save();
    }
    final message = current.message.copyWith(status: MessageStatus.sent);
    final result = await guard<Message>(_s.config, 'outbox send', () => _s.config.remoteOf(message.threadId).send(message, current.members));
    if (result case ChatFailed(:final failure)) return _failed(current, failure);
    final kept = (result as ChatOk<Message>).value;
    items.value = [...items.value.where((i) => i.id != current.id)];
    _progress(current.id, null);
    await _save();
    _misses = 0;
    if (!_sent.isClosed) _sent.add(kept);
    _s.emit(ChatEvent(ChatEventKind.sent, threadId: kept.threadId, messageId: kept.id));
    _finish(current.id, SendDone(kept));
    return true;
  }

  Future<bool> _failed(OutboxItem item, ChatFailure failure) async {
    if (failure == ChatFailure.unreachable || failure == ChatFailure.unknown) {
      _update(item.id, (i) => i.copyWith(tries: i.tries + 1));
      await _save();
      // Everything waiting is queued now: none goes before this one.
      for (final waiting in items.value.where((i) => i.waiting)) {
        _finish(waiting.id, SendQueued(waiting.message));
      }
      return false;
    }
    final failed = item.copyWith(failure: failure, message: item.message.copyWith(status: MessageStatus.failed));
    _update(item.id, (_) => failed);
    _progress(item.id, null);
    await _save();
    _s.emit(ChatEvent(ChatEventKind.failed, threadId: item.message.threadId, messageId: item.id, failure: failure));
    _finish(item.id, SendRefused(failed.message, failure));
    return true;
  }

  void _later() {
    _timer?.cancel();
    final secs = _again[_misses.clamp(0, _again.length - 1)];
    _misses++;
    _timer = Timer(Duration(seconds: secs), () => unawaited(_run()));
    unawaited(quietly(_s.config, 'outbox schedule', _s.config.notifier.schedule));
  }

  /// Tries now (the connection is back).
  void wake() {
    _misses = 0;
    _timer?.cancel();
    unawaited(_run());
  }

  void _update(String id, OutboxItem Function(OutboxItem item) change) =>
      items.value = [for (final i in items.value) i.id == id ? change(i) : i];

  void _progress(String id, double? done) {
    final next = {...progress.value};
    done == null ? next.remove(id) : next[id] = done;
    progress.value = next;
  }

  void _finish(String id, SendResult result) {
    final waiter = _waiters.remove(id);
    if (waiter != null && !waiter.isCompleted) waiter.complete(result);
  }

  Future<void> _save() => quietly(_s.config, 'outbox save', () => _s.config.local.saveOutbox(_s.uid, items.value));

  void _changed() {
    final waiting = items.value.where((i) => i.waiting).length;
    unawaited(quietly(_s.config, 'outbox notice', () => _s.config.notifier.waiting(waiting)));
  }
}
