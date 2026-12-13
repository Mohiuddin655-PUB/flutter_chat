import '../ids.dart';
import '../limits.dart';
import 'chat_file.dart';

part 'message_events.dart';
part 'message_media.dart';

/// What a message says: [TextMessage], [ImageMessage], [MediaMessage], [AudioMessage], [VideoMessage], [LinkMessage]
/// or [CustomMessage]; [UnknownMessage] for a kind a newer version sent. A chat's send takes one; the package adds who, when and its id.
sealed class MessageContent {
  const MessageContent();

  /// Its kind as kept on the server.
  String get kind;

  /// Its files, in order (none for text).
  List<ChatFile> get files => const [];

  /// A short line for the inbox: its text, or empty (the app shows its own word for a photo or a clip).
  String get preview => '';

  /// Every word it holds, for searching (its text, a link's address, a caption).
  String get words => preview;

  /// An event on another message ([target]): an edit, an unsend or a reaction. It changes neither the inbox's last
  /// line nor anyone's unread.
  bool get silent => false;

  /// The message an event is about.
  String? get target => null;

  /// The same content with [files] in place of its own (as they went up).
  MessageContent withFiles(List<ChatFile> files) => this;

  /// Whether it fits [limits]: not empty, not too long, not too many files.
  bool fits(ChatLimits limits);

  /// As the server keeps it; with [local], its files' paths on this phone too.
  Map<String, Object?> toJson({bool local = false});

  /// [value] as one of the kinds; null when it is none, or doesn't fit [limits]. With [local], files still on this
  /// phone are taken too (the outbox's).
  static MessageContent? parse(Object? value, ChatLimits limits, {bool local = false}) {
    if (value is! Map) return null;
    final content = switch (value['kind']) {
      TextMessage.name => TextMessage._parse(value),
      ImageMessage.name => ImageMessage._parse(value, local),
      MediaMessage.name => MediaMessage._parse(value, local),
      AudioMessage.name => AudioMessage._parse(value, local),
      VideoMessage.name => VideoMessage._parse(value, local),
      LinkMessage.name => LinkMessage._parse(value),
      CustomMessage.name => CustomMessage._parse(value),
      EditMessage.name => EditMessage._parse(value, limits),
      UnsendMessage.name => UnsendMessage._parse(value),
      ReactionMessage.name => ReactionMessage._parse(value),
      PinMessage.name => PinMessage._parse(value),
      RemovedMessage.name => const RemovedMessage(),
      SealedMessage.name => SealedMessage._parse(value),
      _ => UnknownMessage._parse(value),
    };
    return content != null && content.fits(limits) ? content : null;
  }
}

/// A kind this version doesn't know: a newer app sent it. Kept as it came, so it keeps its place in the chat (its seq,
/// the unread, the receipts) and the app can say an update shows it. One with a [target] is an event on another
/// message, and silent as the known events are.
final class UnknownMessage extends MessageContent {
  /// [raw], of kind [type].
  const UnknownMessage(this.type, this.raw);

  /// The longest kind taken: anything longer is no kind.
  static const maxType = 32;

  /// Its kind, as the newer app wrote it.
  final String type;

  /// It all, as it came.
  final Map<String, Object?> raw;

  @override
  String get kind => type;
  @override
  bool get silent => target != null;
  @override
  String? get target => switch (raw['target']) {
    final String t when ChatIds.valid(t) => t,
    _ => null,
  };
  @override
  bool fits(ChatLimits limits) => true;
  @override
  Map<String, Object?> toJson({bool local = false}) => raw;

  static UnknownMessage? _parse(Map<Object?, Object?> value) {
    final type = value['kind'];
    if (type is! String || type.isEmpty || type.length > maxType || !value.keys.every((k) => k is String)) return null;
    return UnknownMessage(type, Map<String, Object?>.from(value));
  }
}

List<ChatFile>? _files(Object? value, bool local) {
  if (value is! List) return null;
  final files = [for (final v in value) ?ChatFile.parse(v, local: local)];
  return files.length == value.length ? files : null;
}

bool _secs(Object? value) => value is int && value >= 0;

/// Words, naming some people.
final class TextMessage extends MessageContent {
  /// [text], naming [mentions].
  const TextMessage(this.text, {this.mentions = const []});

  /// Its kind in the JSON.
  static const name = 'text';
  /// The words.
  final String text;

  /// The people it names (their ids), so they may be told.
  final List<String> mentions;

  @override
  String get kind => name;
  @override
  String get preview => text;
  @override
  bool fits(ChatLimits limits) => text.trim().isNotEmpty && text.length <= limits.text && mentions.length <= limits.mentions && mentions.every(ChatIds.valid);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'text': text, if (mentions.isNotEmpty) 'mentions': mentions};

  static TextMessage? _parse(Map<Object?, Object?> value) {
    final text = value['text'], mentions = value['mentions'] ?? const <Object?>[];
    if (text is! String || mentions is! List || mentions.any((m) => m is! String)) return null;
    return TextMessage(text, mentions: mentions.cast<String>());
  }
}

/// Pictures, with a caption.
final class ImageMessage extends MessageContent {
  /// [images], with [text] under them.
  const ImageMessage(this.images, {this.text = ''});

  /// Its kind in the JSON.
  static const name = 'image';
  /// The pictures.
  final List<ChatFile> images;
  /// The caption.
  final String text;

  @override
  String get kind => name;
  @override
  List<ChatFile> get files => images;
  @override
  String get preview => text;
  @override
  ImageMessage withFiles(List<ChatFile> files) => ImageMessage(files, text: text);
  @override
  bool fits(ChatLimits limits) => images.isNotEmpty && images.length <= limits.files && text.length <= limits.text;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'images': [for (final f in images) f.toJson(local: local)], if (text.isNotEmpty) 'text': text};

  static ImageMessage? _parse(Map<Object?, Object?> value, bool local) {
    final images = _files(value['images'], local), text = value['text'] ?? '';
    return images != null && text is String ? ImageMessage(images, text: text) : null;
  }
}

/// A voice clip.
final class AudioMessage extends MessageContent {
  /// [clip], [secs] long, with its [wave].
  const AudioMessage(this.clip, {required this.secs, this.wave = const []});

  /// Its kind in the JSON.
  static const name = 'audio';
  /// The clip.
  final ChatFile clip;
  /// How long it is, in seconds.
  final int secs;
  /// How loud it was, in even steps, each 0 to 100 (at most [maxWave]); empty when not kept (an older app's).
  final List<int> wave;

  /// The most steps a wave keeps.
  static const maxWave = 100;

  @override
  String get kind => name;
  @override
  List<ChatFile> get files => [clip];
  @override
  AudioMessage withFiles(List<ChatFile> files) => AudioMessage(files.first, secs: secs, wave: wave);
  @override
  bool fits(ChatLimits limits) => secs >= 0 && wave.length <= maxWave && wave.every((v) => v >= 0 && v <= 100);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'clip': clip.toJson(local: local), 'secs': secs, if (wave.isNotEmpty) 'wave': wave};

  static AudioMessage? _parse(Map<Object?, Object?> value, bool local) {
    final clip = ChatFile.parse(value['clip'], local: local), secs = value['secs'], wave = value['wave'];
    // A wave that isn't one is left out: the clip still plays.
    final steps = wave is List && wave.every((v) => v is int) ? wave.cast<int>() : const <int>[];
    return clip != null && _secs(secs) ? AudioMessage(clip, secs: secs as int, wave: steps) : null;
  }
}

/// A video, with a still and a caption.
final class VideoMessage extends MessageContent {
  /// [clip], [secs] long, shown as [thumb] before it plays.
  const VideoMessage(this.clip, {required this.secs, this.thumb, this.text = ''});

  /// Its kind in the JSON.
  static const name = 'video';
  /// The video.
  final ChatFile clip;
  /// A still to show before it plays.
  final ChatFile? thumb;
  /// How long it is, in seconds.
  final int secs;
  /// The caption.
  final String text;

  @override
  String get kind => name;
  @override
  List<ChatFile> get files => [clip, ?thumb];
  @override
  String get preview => text;
  @override
  VideoMessage withFiles(List<ChatFile> files) => VideoMessage(files.first, secs: secs, thumb: files.length > 1 ? files[1] : null, text: text);
  @override
  bool fits(ChatLimits limits) => secs >= 0 && text.length <= limits.text;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'clip': clip.toJson(local: local), 'thumb': ?thumb?.toJson(local: local), 'secs': secs, if (text.isNotEmpty) 'text': text};

  static VideoMessage? _parse(Map<Object?, Object?> value, bool local) {
    final clip = ChatFile.parse(value['clip'], local: local), secs = value['secs'], text = value['text'] ?? '';
    final thumb = value['thumb'] == null ? null : ChatFile.parse(value['thumb'], local: local);
    if (clip == null || !_secs(secs) || text is! String || (value['thumb'] != null && thumb == null)) return null;
    return VideoMessage(clip, secs: secs as int, thumb: thumb, text: text);
  }
}

/// A link, with words.
final class LinkMessage extends MessageContent {
  /// [url], with [text].
  const LinkMessage(this.url, {this.text = ''});

  /// Its kind in the JSON.
  static const name = 'link';
  /// The address.
  final String url;
  /// The words with it.
  final String text;

  @override
  String get kind => name;
  @override
  String get preview => text.isEmpty ? url : text;
  @override
  String get words => '$text $url';
  @override
  bool fits(ChatLimits limits) => Uri.tryParse(url)?.hasScheme == true && url.length <= limits.text && text.length <= limits.text;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'url': url, if (text.isNotEmpty) 'text': text};

  static LinkMessage? _parse(Map<Object?, Object?> value) {
    final url = value['url'], text = value['text'] ?? '';
    return url is String && text is String ? LinkMessage(url, text: text) : null;
  }
}

/// An app's own kind ([type]), with plain values only ([data]: strings, numbers, booleans, lists and maps of them);
/// the package keeps it as it is and the app shows it.
final class CustomMessage extends MessageContent {
  /// The app's own kind [type], holding [data], shown elsewhere as [text].
  const CustomMessage(this.type, this.data, {this.text = ''});

  /// Its kind in the JSON.
  static const name = 'custom';
  /// The app's own kind.
  final String type;
  /// What it holds (JSON).
  final Map<String, Object?> data;
  /// What other apps or a preview show.
  final String text;

  @override
  String get kind => name;
  @override
  String get preview => text;
  @override
  bool fits(ChatLimits limits) => type.isNotEmpty && text.length <= limits.text && _plain(data);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'type': type, 'data': data, if (text.isNotEmpty) 'text': text};

  static CustomMessage? _parse(Map<Object?, Object?> value) {
    final type = value['type'], data = value['data'], text = value['text'] ?? '';
    if (type is! String || data is! Map || text is! String) return null;
    return CustomMessage(type, Map<String, Object?>.from(data), text: text);
  }

  static bool _plain(Object? v) => switch (v) {
    null || String() || num() || bool() => true,
    List() => v.every(_plain),
    Map() => v.keys.every((k) => k is String) && v.values.every(_plain),
    _ => false,
  };
}
