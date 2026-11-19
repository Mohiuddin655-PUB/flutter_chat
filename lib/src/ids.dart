import 'dart:math';

/// Ids made on the phone, so a retry or a double tap never makes a second thing. An id is only a name: nothing is read
/// from it, lists sort by time or seq, never by id, and [valid] takes any later kind of id too.
abstract final class ChatIds {
  /// When ids start counting: 2026-01-01T00:00Z (42 bits of ms last until 2165).
  static final _epoch = DateTime.utc(2026).millisecondsSinceEpoch;
  static final _random = Random.secure();
  static final _shape = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  /// A new id: the ms since the start (42 bits), then 21 random bits, as a number in a string.
  static String next({DateTime? now}) {
    final ms = max(0, (now ?? DateTime.now()).millisecondsSinceEpoch - _epoch);
    return ((ms << 21) | _random.nextInt(1 << 21)).toString();
  }

  /// Any id this package or a server may give: 1 to 64 letters, digits, "_" or "-".
  static bool valid(Object? id) => id is String && _shape.hasMatch(id);

  /// The name of [a] and [b]'s one thread's pair record: their ids, the smaller first, joined by "_".
  static String pair(String a, String b) => a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';
}
