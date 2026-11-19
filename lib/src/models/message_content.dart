import '../ids.dart';
import '../limits.dart';
import 'chat_file.dart';

/// What a message says: [TextMessage], [ImageMessage], [AudioMessage], [VideoMessage], [LinkMessage] or
/// [CustomMessage]. A chat's send takes one; the package adds who, when and its id.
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
      AudioMessage.name => AudioMessage._parse(value, local),
      VideoMessage.name => VideoMessage._parse(value, local),
      LinkMessage.name => LinkMessage._parse(value),
      CustomMessage.name => CustomMessage._parse(value),
      EditMessage.name => EditMessage._parse(value, limits),
      UnsendMessage.name => UnsendMessage._parse(value),
      ReactionMessage.name => ReactionMessage._parse(value),
      SealedMessage.name => SealedMessage._parse(value),
      _ => null,
    };
    return content != null && content.fits(limits) ? content : null;
  }
}

List<ChatFile>? _files(Object? value, bool local) {
  if (value is! List) return null;
  final files = [for (final v in value) ?ChatFile.parse(v, local: local)];
  return files.length == value.length ? files : null;
}

bool _secs(Object? value) => value is int && value >= 0;

final class TextMessage extends MessageContent {
  const TextMessage(this.text, {this.mentions = const []});

  static const name = 'text';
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

  static TextMessage? _parse(Map value) {
    final text = value['text'], mentions = value['mentions'] ?? const [];
    if (text is! String || mentions is! List || mentions.any((m) => m is! String)) return null;
    return TextMessage(text, mentions: mentions.cast<String>());
  }
}

final class ImageMessage extends MessageContent {
  const ImageMessage(this.images, {this.text = ''});

  static const name = 'image';
  final List<ChatFile> images;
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

  static ImageMessage? _parse(Map value, bool local) {
    final images = _files(value['images'], local), text = value['text'] ?? '';
    return images != null && text is String ? ImageMessage(images, text: text) : null;
  }
}

final class AudioMessage extends MessageContent {
  const AudioMessage(this.clip, {required this.secs});

  static const name = 'audio';
  final ChatFile clip;
  final int secs;

  @override
  String get kind => name;
  @override
  List<ChatFile> get files => [clip];
  @override
  AudioMessage withFiles(List<ChatFile> files) => AudioMessage(files.first, secs: secs);
  @override
  bool fits(ChatLimits limits) => secs >= 0;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'clip': clip.toJson(local: local), 'secs': secs};

  static AudioMessage? _parse(Map value, bool local) {
    final clip = ChatFile.parse(value['clip'], local: local), secs = value['secs'];
    return clip != null && _secs(secs) ? AudioMessage(clip, secs: secs as int) : null;
  }
}

final class VideoMessage extends MessageContent {
  const VideoMessage(this.clip, {required this.secs, this.thumb, this.text = ''});

  static const name = 'video';
  final ChatFile clip;
  final ChatFile? thumb;
  final int secs;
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

  static VideoMessage? _parse(Map value, bool local) {
    final clip = ChatFile.parse(value['clip'], local: local), secs = value['secs'], text = value['text'] ?? '';
    final thumb = value['thumb'] == null ? null : ChatFile.parse(value['thumb'], local: local);
    if (clip == null || !_secs(secs) || text is! String || (value['thumb'] != null && thumb == null)) return null;
    return VideoMessage(clip, secs: secs as int, thumb: thumb, text: text);
  }
}

final class LinkMessage extends MessageContent {
  const LinkMessage(this.url, {this.text = ''});

  static const name = 'link';
  final String url;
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

  static LinkMessage? _parse(Map value) {
    final url = value['url'], text = value['text'] ?? '';
    return url is String && text is String ? LinkMessage(url, text: text) : null;
  }
}

/// An app's own kind ([type]), with plain values only ([data]: strings, numbers, booleans, lists and maps of them);
/// the package keeps it as it is and the app shows it.
final class CustomMessage extends MessageContent {
  const CustomMessage(this.type, this.data, {this.text = ''});

  static const name = 'custom';
  final String type;
  final Map<String, Object?> data;
  final String text;

  @override
  String get kind => name;
  @override
  String get preview => text;
  @override
  bool fits(ChatLimits limits) => type.isNotEmpty && text.length <= limits.text && _plain(data);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'type': type, 'data': data, if (text.isNotEmpty) 'text': text};

  static CustomMessage? _parse(Map value) {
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

/// [target]'s new content (only its sender edits it; an event's own content can't be one).
final class EditMessage extends MessageContent {
  const EditMessage(this.target, this.content);

  static const name = 'edit';
  @override
  final String target;
  final MessageContent content;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target) && !content.silent && content.fits(limits);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target, 'content': content.toJson(local: local)};

  static EditMessage? _parse(Map value, ChatLimits limits) {
    final target = value['target'], content = MessageContent.parse(value['content'], limits);
    return target is String && content != null ? EditMessage(target, content) : null;
  }
}

/// [target] taken back by its sender: everyone sees it was unsent, not what it said.
final class UnsendMessage extends MessageContent {
  const UnsendMessage(this.target);

  static const name = 'unsend';
  @override
  final String target;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target};

  static UnsendMessage? _parse(Map value) => value['target'] is String ? UnsendMessage(value['target'] as String) : null;
}

/// The sender's [emoji] on [target], put on or ([add] false) taken off.
final class ReactionMessage extends MessageContent {
  const ReactionMessage(this.target, this.emoji, {this.add = true});

  static const name = 'reaction';
  @override
  final String target;
  final String emoji;
  final bool add;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target) && emoji.isNotEmpty && emoji.length <= 16;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target, 'emoji': emoji, if (!add) 'add': false};

  static ReactionMessage? _parse(Map value) {
    final target = value['target'], emoji = value['emoji'], add = value['add'] ?? true;
    return target is String && emoji is String && add is bool ? ReactionMessage(target, emoji, add: add) : null;
  }
}

/// Words the server can't read (end-to-end encryption): what [ChatCipher] made of a message for its members. Only
/// [silent] (an event's mark) stays readable, so the server keeps rows and unread right. Shown as it is when it
/// can't be opened.
final class SealedMessage extends MessageContent {
  const SealedMessage(this.scheme, this.data, {this.quiet = false});

  static const name = 'sealed';

  /// The cipher's own name and version, and what it made.
  final String scheme;
  final String data;
  final bool quiet;

  @override
  String get kind => name;
  @override
  bool get silent => quiet;
  @override
  bool fits(ChatLimits limits) => scheme.isNotEmpty && data.isNotEmpty && data.length <= limits.sealed;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'scheme': scheme, 'data': data, if (quiet) 'silent': true};

  static SealedMessage? _parse(Map value) {
    final scheme = value['scheme'], data = value['data'], quiet = value['silent'] ?? false;
    return scheme is String && data is String && quiet is bool ? SealedMessage(scheme, data, quiet: quiet) : null;
  }
}
