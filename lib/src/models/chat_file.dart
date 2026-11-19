/// A file of a message: on this phone ([local]) until it is up, then on the server ([remote]).
class ChatFile {
  /// A file on this phone ([local]), up ([remote]), or both.
  const ChatFile({this.local, this.remote, this.size = 0, this.type = '', this.width = 0, this.height = 0, this.blurhash = ''});

  /// Its path on this phone.
  final String? local;

  /// Where the server keeps it (a path or a link, as the adapter gives it).
  final String? remote;

  /// Its size in bytes, and its media type ("image/jpeg").
  final int size;
  /// Its media type, such as image/jpeg.
  final String type;

  /// A picture's size in pixels (0: not known) and its blurhash, so the app draws its place and a blur before it loads.
  final int width;
  /// A picture's height in pixels (0: not known).
  final int height;
  /// A picture's blurhash, empty when not known.
  final String blurhash;

  /// The same file kept at [local] on this phone.
  ChatFile at(String local) => ChatFile(local: local, remote: remote, size: size, type: type, width: width, height: height, blurhash: blurhash);

  /// The same file, up at [remote].
  ChatFile up(String remote) => ChatFile(local: local, remote: remote, size: size, type: type, width: width, height: height, blurhash: blurhash);

  /// As the server keeps it; with [local], as this phone keeps it too (its path on the phone).
  Map<String, Object?> toJson({bool local = false}) => {
    'remote': ?remote,
    if (local) 'local': ?this.local,
    'size': size,
    'type': type,
    if (width > 0) 'w': width,
    if (height > 0) 'h': height,
    if (blurhash.isNotEmpty) 'blur': blurhash,
  };

  /// [value] when it is a file the server keeps (a [remote] one); with [local], one still on this phone too.
  static ChatFile? parse(Object? value, {bool local = false}) {
    if (value is! Map) return null;
    final remote = value['remote'], path = local ? value['local'] : null, size = value['size'] ?? 0, type = value['type'] ?? '';
    final width = value['w'] ?? 0, height = value['h'] ?? 0, blur = value['blur'] ?? '';
    if (width is! int || height is! int || blur is! String || blur.length > 100) return null;
    if ((remote != null && remote is! String) || (path != null && path is! String) || size is! int || size < 0 || type is! String) return null;
    final from = remote as String?, at = path as String?;
    if ((from ?? '').isEmpty && (at ?? '').isEmpty) return null;
    return ChatFile(local: at, remote: from, size: size, type: type, width: width, height: height, blurhash: blur);
  }
}
