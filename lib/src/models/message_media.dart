part of 'message_content.dart';

/// One of a [MediaMessage]'s: a photo, or a video with its length and a still to show before it plays.
final class MediaItem {
  /// A photo.
  const MediaItem.image(this.file) : secs = null, thumb = null;

  /// A video, [secs] long, shown as [thumb] before it plays.
  const MediaItem.video(this.file, {required int this.secs, this.thumb});

  /// Its kind in the JSON: a photo's, or a video's.
  static const imageKind = 'image', videoKind = 'video';

  /// The photo, or the video.
  final ChatFile file;

  /// A video's length in seconds; null for a photo.
  final int? secs;

  /// A video's still; null for a photo, or a video without one.
  final ChatFile? thumb;

  /// Whether it is a video.
  bool get video => secs != null;

  /// Its files, in order: the photo or video, then a video's still.
  List<ChatFile> get files => [file, ?thumb];

  /// The same, with [files] in place of its own, taken in [files]' order.
  MediaItem _with(List<ChatFile> files) => video ? MediaItem.video(files.first, secs: secs!, thumb: thumb == null ? null : files[1]) : MediaItem.image(files.first);

  Map<String, Object?> _toJson(bool local) => {
    'kind': video ? videoKind : imageKind,
    'file': file.toJson(local: local),
    if (video) 'secs': secs,
    'thumb': ?thumb?.toJson(local: local),
  };

  static MediaItem? _parse(Object? value, bool local) {
    if (value is! Map) return null;
    final file = ChatFile.parse(value['file'], local: local);
    if (file == null) return null;
    switch (value['kind']) {
      case imageKind:
        return value['secs'] == null && value['thumb'] == null ? MediaItem.image(file) : null;
      case videoKind:
        final secs = value['secs'], thumb = value['thumb'] == null ? null : ChatFile.parse(value['thumb'], local: local);
        if (!_secs(secs) || (value['thumb'] != null && thumb == null)) return null;
        return MediaItem.video(file, secs: secs as int, thumb: thumb);
      default:
        return null;
    }
  }
}

/// Photos and videos together, in the order they were picked, with a caption. Older messages keep their own kinds
/// ([ImageMessage], [VideoMessage]).
final class MediaMessage extends MessageContent {
  /// [items], with [text] under them.
  const MediaMessage(this.items, {this.text = ''});

  /// Its kind in the JSON.
  static const name = 'media';

  /// The photos and videos.
  final List<MediaItem> items;

  /// The caption.
  final String text;

  /// How many of [items] are videos.
  int get videos => items.where((item) => item.video).length;

  @override
  String get kind => name;
  @override
  List<ChatFile> get files => [for (final item in items) ...item.files];
  @override
  String get preview => text;
  @override
  MediaMessage withFiles(List<ChatFile> files) {
    var at = 0;
    final items = [
      for (final item in this.items) item._with(files.sublist(at, at += item.files.length)),
    ];
    return MediaMessage(items, text: text);
  }

  @override
  bool fits(ChatLimits limits) => items.isNotEmpty && items.length <= limits.files && text.length <= limits.text;
  @override
  Map<String, Object?> toJson({bool local = false}) => {
    'kind': name,
    'items': [for (final item in items) item._toJson(local)],
    if (text.isNotEmpty) 'text': text,
  };

  static MediaMessage? _parse(Map<Object?, Object?> value, bool local) {
    final list = value['items'], text = value['text'] ?? '';
    if (list is! List || text is! String) return null;
    final items = [for (final v in list) ?MediaItem._parse(v, local)];
    return items.length == list.length ? MediaMessage(items, text: text) : null;
  }
}

/// Photos and videos read alike, whatever kind they were sent as.
extension MessageMedia on MessageContent {
  /// Its photos and videos as one [MediaMessage]: an older [ImageMessage] or [VideoMessage] read as one too, so an app
  /// shows them all alike; null for any other kind. What the server keeps doesn't change.
  MediaMessage? get asMedia => switch (this) {
    final MediaMessage m => m,
    ImageMessage(:final images, :final text) => MediaMessage([for (final f in images) MediaItem.image(f)], text: text),
    VideoMessage(:final clip, :final secs, :final thumb, :final text) => MediaMessage([MediaItem.video(clip, secs: secs, thumb: thumb)], text: text),
    _ => null,
  };
}
