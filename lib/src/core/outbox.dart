import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/chat_event.dart';
import '../models/chat_failure.dart';
import '../models/chat_file.dart';
import '../models/chat_page.dart';
import '../models/chat_result.dart';
import '../models/inbox_entry.dart';
import '../models/message.dart';
import '../models/outbox_item.dart';
import '../models/send_result.dart';
import 'guard.dart';
import 'session.dart';

/// Every message goes out through here, in the order written: kept on the phone first, its files up, then the
/// message. Offline it waits and tries again, later less often; refused, it stays as failed until the user tries it
/// again or drops it.
class Outbox {
  /// The signed-in user's outbox.
  Outbox(this._s);

  final ChatSession _s;

  /// What waits or failed, oldest first.
  final items = ValueNotifier<List<OutboxItem>>(const []);

  /// How far each waiting message's files are, 0 to 1.
  final progress = ValueNotifier<Map<String, double>>(const {});

  /// Each message the server took, with its seq.
  final _sent = StreamController<Message>.broadcast();
  /// Each message the server took, with its seq.
  Stream<Message> get sent => _sent.stream;

  /// Seconds before each try again while offline.
  static const _again = [2, 5, 15, 30, 60];
  static final _jitter = Random();

  final _waiters = <String, Completer<SendResult>>{};
  Timer? _timer;
  int _misses = 0;
  bool _running = false;

  /// Asked to run while running: it runs again as soon as it ends.
  bool _rerun = false;
  bool _closed = false;

  /// What this phone kept loaded, then sent in turn.
  Future<void> start() async {
    items.value = await kept(_s.config, 'outbox kept', () => _s.config.local.outbox(_s.uid), const <OutboxItem>[]);
    _changed();
    unawaited(_run());
  }

  /// [item] kept and sent in its turn: what its first try did.
  Future<SendResult> add(OutboxItem item) {
    final done = _waiters[item.id] = Completer<SendResult>();
    items.value = [...items.value.where((i) => i.id != item.id), item];
    // Kept first, then the background job asked for at once: the app may be gone before this send ends.
    unawaited(_change((kept) => [...kept.where((i) => i.id != item.id), item]).then((_) => quietly(_s.config, 'outbox schedule', _s.config.notifier.schedule)).then((_) => _run()));
    return done.future;
  }

  /// A failed message tried again, with the same id.
  Future<SendResult> retry(String id) {
    final done = _waiters[id] = Completer<SendResult>();
    OutboxItem again(OutboxItem i) => i.copyWith(retry: true, message: i.message.copyWith(status: MessageStatus.sending));
    _update(id, again);
    unawaited(_change((kept) => _with(kept, id, again)).then((_) => _run()));
    return done.future;
  }

  /// Messages the server holds (heard back in their chat): a failed copy of one left here went after all (its answer was
  /// lost on the way), so it is done, not failed, and says "not sent" nowhere.
  Future<void> landed(Iterable<String> ids) async {
    final held = ids.toSet();
    final done = [for (final i in items.value) if (!i.waiting && held.contains(i.id)) i];
    if (done.isEmpty) return;
    final gone = {for (final i in done) i.id};
    await _change((kept) => [...kept.where((i) => !gone.contains(i.id))]);
    for (final item in done) {
      await _drop(item);
    }
  }

  /// Each chat's row seq last checked for its failed messages ([check]), so a row is read for them once.
  final _checked = <String, int>{};

  /// Chat [row]'s failed messages, when its newest message is the user's and newer than when it was last checked: its
  /// newest messages read once, and the failed ones found there cleared ([landed]), so its row stops saying "not sent"
  /// though the chat is never opened. Nothing is read while none of its messages failed.
  Future<void> check(InboxEntry row) async {
    final failed = items.value.where((i) => !i.waiting && i.message.threadId == row.threadId).length;
    if (failed == 0 || row.from != _s.uid || row.seq <= (_checked[row.threadId] ?? 0)) return;
    _checked[row.threadId] = row.seq;
    final page = await guard<ChatPage<Message>>(
      _s.config,
      'outbox check',
      () => _s.config.remoteOf(row.threadId).before(row.threadId, row.seq + 1, limit: failed + _checkMargin),
    );
    if (page case ChatOk(:final value)) await landed([for (final m in value.items) m.id]);
  }

  /// How many more of a chat's newest messages [check] reads than it has failed: others may have come after them.
  static const _checkMargin = 10;

  /// A message dropped before it went: its uploads stopped and deleted.
  Future<void> cancel(String id) async {
    final item = items.value.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    items.value = [...items.value.where((i) => i.id != id)];
    _progress(id, null);
    _finish(id, const SendInvalid(ChatFailure.canceled));
    await _change((kept) => [...kept.where((i) => i.id != id)]);
    await _drop(item);
    await quietly(_s.config, 'outbox cancel', () => _s.config.files.cancel(item.message.threadId, id));
  }

  /// Stops sending: every waiting call says it is queued.
  void close() {
    _closed = true;
    _timer?.cancel();
    for (final item in items.value) {
      _finish(item.id, SendQueued(item.message));
    }
    unawaited(_sent.close());
  }

  /// How long a runner holds the outbox, and how often it says it still does.
  static const _hold = Duration(seconds: 30);
  static const _renew = Duration(seconds: 10);

  Future<bool> _lease() async {
    try {
      return await _s.config.local.lease(_s.uid, _s.config.runner, until: DateTime.now().add(_hold));
    } on Object catch (error, stack) {
      tell(_s.config, error, stack, 'outbox lease');
      return false;
    }
  }

  Future<void> _run() async {
    if (_closed) return;
    if (_running) {
      _rerun = true;
      return;
    }
    if (!items.value.any((i) => i.waiting)) return;
    _running = true;
    if (!await _lease()) {
      // Another runner (the app or its job) sends it now: this one looks again later.
      _running = false;
      for (final waiting in items.value.where((i) => i.waiting)) {
        _finish(waiting.id, SendQueued(waiting.message));
      }
      _later();
      return;
    }
    // The other runner may have sent, added or dropped messages since this one last looked (chat_background 12).
    items.value = await kept(_s.config, 'outbox kept', () => _s.config.local.outbox(_s.uid), items.value);
    final renew = Timer.periodic(_renew, (_) => unawaited(_lease()));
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
      renew.cancel();
      await quietly(_s.config, 'outbox release', () => _s.config.local.release(_s.uid, _s.config.runner));
      _running = false;
      _changed();
      if (_rerun) {
        _rerun = false;
        _timer?.cancel();
        unawaited(_run());
      }
    }
  }

  /// [item] up and sent; false when the server can't be reached (it waits).
  Future<bool> _send(OutboxItem item) async {
    var current = item;
    final files = [...current.message.content.files];
    final done = <int, double>{};
    void moved(int n, double part) {
      done[n] = part;
      final upAlready = current.up.length;
      _progress(current.id, (upAlready + done.values.fold<double>(0, (a, b) => a + b)) / files.length);
    }

    // Up to [ChatLimits.uploads] of its files at once.
    final waiting = [for (var n = 0; n < files.length; n++) if (!current.up.contains(n)) n];
    for (var start = 0; start < waiting.length; start += _s.config.limits.uploads) {
      final batch = waiting.skip(start).take(_s.config.limits.uploads).toList();
      final puts = await Future.wait([
        for (final n in batch)
          guard<ChatFile>(_s.config, 'outbox upload', () {
            final file = files[n], threadId = current.message.threadId;
            // Up already in another chat (a forward): copied on the server, not sent up again.
            if (file.local == null && file.remote != null) {
              return _s.config.files.copy(file, threadId: threadId, messageId: current.id, n: n, sender: _s.uid, members: current.members);
            }
            return _s.config.files.put(file, threadId: threadId, messageId: current.id, n: n, sender: _s.uid, members: current.members, progress: (part) => moved(n, part));
          }, timeout: _s.config.limits.uploadTimeout),
      ]);
      for (final (i, put) in puts.indexed) {
        if (put case ChatFailed(:final failure)) return _failed(current, failure);
        files[batch[i]] = (put as ChatOk<ChatFile>).value;
        done.remove(batch[i]);
      }
      final up = current = current.copyWith(up: {...current.up, ...batch}, message: current.message.copyWith(content: current.message.content.withFiles(files)));
      await _change((kept) => _with(kept, up.id, (_) => up));
      // Dropped meanwhile (by the other runner): it isn't sent.
      if (!items.value.any((i) => i.id == up.id)) return true;
    }
    final message = current.message.copyWith(status: MessageStatus.sent);
    final ChatResult<Message> result;
    try {
      // Sealed only for the server: the phone keeps it open.
      final sealed = await _s.seal(message, current.members);
      result = await guard<Message>(_s.config, 'outbox send', () => _s.config.remoteOf(message.threadId).send(sealed, current.members, mode: _s.config.sendMode, fallback: _s.config.sendFallback));
    } on Object catch (error, stack) {
      tell(_s.config, error, stack, 'seal');
      return _failed(current, ChatFailure.unknown);
    }
    if (result case ChatFailed(:final failure)) return _failed(current, failure);
    final kept = (result as ChatOk<Message>).value.copyWith(content: message.content);
    final sentId = current.id;
    // Told first, so its chat holds it as sent before it leaves the outbox and it never drops out between the two.
    if (!_sent.isClosed) _sent.add(kept);
    await _change((list) => [...list.where((i) => i.id != sentId)]);
    _progress(sentId, null);
    await _drop(item);
    _misses = 0;
    _s.emit(ChatEvent(ChatEventKind.sent, threadId: kept.threadId, messageId: kept.id));
    _finish(current.id, SendDone(kept));
    return true;
  }

  Future<bool> _failed(OutboxItem item, ChatFailure failure) async {
    if (failure == ChatFailure.unreachable || failure == ChatFailure.unknown) {
      await _change((kept) => _with(kept, item.id, (i) => i.copyWith(tries: i.tries + 1)));
      // Everything waiting is queued now: none goes before this one.
      for (final waiting in items.value.where((i) => i.waiting)) {
        _finish(waiting.id, SendQueued(waiting.message));
      }
      return false;
    }
    // Not allowed (an adult photo): gone from the outbox and the chat, with its files, never tried again; the app says
    // why from the failed event.
    if (failure == ChatFailure.inappropriate) {
      await _change((kept) => [...kept.where((i) => i.id != item.id)]);
      _progress(item.id, null);
      await _drop(item);
      _s.emit(ChatEvent(ChatEventKind.failed, threadId: item.message.threadId, messageId: item.id, failure: failure));
      _finish(item.id, SendRefused(item.message.copyWith(status: MessageStatus.failed), failure));
      return true;
    }
    final failed = item.copyWith(failure: failure, message: item.message.copyWith(status: MessageStatus.failed));
    await _change((kept) => _with(kept, item.id, (_) => failed));
    _progress(item.id, null);
    _s.emit(ChatEvent(ChatEventKind.failed, threadId: item.message.threadId, messageId: item.id, failure: failure));
    _finish(item.id, SendRefused(failed.message, failure));
    return true;
  }

  void _later() {
    _timer?.cancel();
    final secs = _again[_misses.clamp(0, _again.length - 1)];
    _misses++;
    // Up to a fifth more or less, so phones that went offline together don't all come back at once.
    final ms = (secs * 1000 * (0.8 + _jitter.nextDouble() * 0.4)).round();
    _timer = Timer(Duration(milliseconds: ms), () => unawaited(_run()));
    unawaited(quietly(_s.config, 'outbox schedule', _s.config.notifier.schedule));
  }

  /// Tries now (the connection is back).
  void wake() {
    _misses = 0;
    _timer?.cancel();
    unawaited(_run());
  }

  /// [item]'s kept copies of its files, no longer needed.
  Future<void> _drop(OutboxItem item) async {
    for (final f in item.message.content.files) {
      final local = f.local;
      if (local != null) await quietly(_s.config, 'outbox drop', () => _s.config.local.dropFile(_s.uid, local));
    }
  }

  void _update(String id, OutboxItem Function(OutboxItem item) change) => items.value = _with(items.value, id, change);

  static List<OutboxItem> _with(List<OutboxItem> list, String id, OutboxItem Function(OutboxItem item) change) => [
    for (final i in list) i.id == id ? change(i) : i,
  ];

  /// [change] made on the outbox as this phone keeps it now, so neither runner loses what the other did
  /// (chat_background 13); shown as written.
  Future<void> _change(List<OutboxItem> Function(List<OutboxItem> kept) change) async {
    items.value = await kept(_s.config, 'outbox change', () => _s.config.local.changeOutbox(_s.uid, change), change(items.value));
  }

  void _progress(String id, double? done) {
    final next = {...progress.value};
    done == null ? next.remove(id) : next[id] = done;
    progress.value = next;
  }

  void _finish(String id, SendResult result) {
    final waiter = _waiters.remove(id);
    if (waiter != null && !waiter.isCompleted) waiter.complete(result);
  }

  void _changed() {
    final waiting = items.value.where((i) => i.waiting).length;
    unawaited(quietly(_s.config, 'outbox notice', () => _s.config.notifier.waiting(waiting)));
  }
}
