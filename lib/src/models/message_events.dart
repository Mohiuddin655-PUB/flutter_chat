part of 'message_content.dart';

/// [target]'s new content (only its sender edits it; an event's own content can't be one).
final class EditMessage extends MessageContent {
  /// [target] now says [content].
  const EditMessage(this.target, this.content);

  /// Its kind in the JSON.
  static const name = 'edit';
  @override
  final String target;
  /// What the message says now.
  final MessageContent content;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target) && !content.silent && content.fits(limits);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target, 'content': content.toJson(local: local)};

  static EditMessage? _parse(Map<Object?, Object?> value, ChatLimits limits) {
    final target = value['target'], content = MessageContent.parse(value['content'], limits);
    return target is String && content != null ? EditMessage(target, content) : null;
  }
}

/// [target] taken back by its sender: everyone sees it was unsent, not what it said.
final class UnsendMessage extends MessageContent {
  /// [target] taken back.
  const UnsendMessage(this.target);

  /// Its kind in the JSON.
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

  static UnsendMessage? _parse(Map<Object?, Object?> value) => value['target'] is String ? UnsendMessage(value['target'] as String) : null;
}

/// The sender's [emoji] on [target], put on or ([add] false) taken off.
final class ReactionMessage extends MessageContent {
  /// [emoji] put on [target] ([add]) or taken off.
  const ReactionMessage(this.target, this.emoji, {this.add = true});

  /// Its kind in the JSON.
  static const name = 'reaction';
  @override
  final String target;
  /// The emoji.
  final String emoji;
  /// Put on (true) or taken off.
  final bool add;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target) && emoji.isNotEmpty && emoji.length <= 16;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target, 'emoji': emoji, if (!add) 'add': false};

  static ReactionMessage? _parse(Map<Object?, Object?> value) {
    final target = value['target'], emoji = value['emoji'], add = value['add'] ?? true;
    return target is String && emoji is String && add is bool ? ReactionMessage(target, emoji, add: add) : null;
  }
}

/// Words the server can't read (end-to-end encryption): what [ChatCipher] made of a message for its members. Only
/// [silent] (an event's mark) stays readable, so the server keeps rows and unread right. Shown as it is when it
/// can't be opened.
final class SealedMessage extends MessageContent {
  /// [data] sealed with [scheme]; [quiet] when the message inside is an event.
  const SealedMessage(this.scheme, this.data, {this.quiet = false});

  /// Its kind in the JSON.
  static const name = 'sealed';

  /// The cipher's own name and version, and what it made.
  final String scheme;
  /// The sealed message.
  final String data;
  /// Whether the message inside is an event (it moves no preview).
  final bool quiet;

  @override
  String get kind => name;
  @override
  bool get silent => quiet;
  @override
  bool fits(ChatLimits limits) => scheme.isNotEmpty && data.isNotEmpty && data.length <= limits.sealed;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'scheme': scheme, 'data': data, if (quiet) 'silent': true};

  static SealedMessage? _parse(Map<Object?, Object?> value) {
    final scheme = value['scheme'], data = value['data'], quiet = value['silent'] ?? false;
    return scheme is String && data is String && quiet is bool ? SealedMessage(scheme, data, quiet: quiet) : null;
  }
}

/// What an unsent message holds once its words and files are gone (on this phone too).
final class RemovedMessage extends MessageContent {
  /// Nothing left of the message.
  const RemovedMessage();

  /// Its kind in the JSON.
  static const name = 'removed';

  @override
  String get kind => name;
  @override
  bool fits(ChatLimits limits) => true;
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name};
}

/// [target] pinned in the chat (or, [pin] false, taken off its pins) by any member.
final class PinMessage extends MessageContent {
  /// [target] pinned, or taken off the pins when [pin] is false.
  const PinMessage(this.target, {this.pin = true});

  /// Its kind in the JSON.
  static const name = 'pin';
  @override
  final String target;
  /// Pinned (true) or taken off.
  final bool pin;

  @override
  String get kind => name;
  @override
  bool get silent => true;
  @override
  bool fits(ChatLimits limits) => ChatIds.valid(target);
  @override
  Map<String, Object?> toJson({bool local = false}) => {'kind': name, 'target': target, if (!pin) 'pin': false};

  static PinMessage? _parse(Map<Object?, Object?> value) {
    final target = value['target'], pin = value['pin'] ?? true;
    return target is String && pin is bool ? PinMessage(target, pin: pin) : null;
  }
}
