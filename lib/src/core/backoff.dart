import 'dart:math';

/// How long to wait before trying a failed watch again: 1 s, then twice as long each time up to a minute, give or take
/// a fifth, so a server that is down isn't hit every few seconds by every phone at once.
class Backoff {
  int _fails = 0;
  static final _jitter = Random();

  /// The wait before the next try, counting this failure.
  Duration next() {
    final ms = min(1000 * (1 << min(_fails++, 6)), 60000);
    return Duration(milliseconds: ms * (80 + _jitter.nextInt(41)) ~/ 100);
  }

  /// It worked: the next failure waits the shortest again.
  void reset() => _fails = 0;
}
