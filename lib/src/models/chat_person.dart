/// Someone as the app shows them: their [name] and [avatar], and anything else of the app's own ([extra]).
class ChatPerson {
  /// Person [id], as the app knows them.
  const ChatPerson({required this.id, this.name = '', this.avatar = '', this.extra = const {}});

  /// Their user id.
  final String id;
  /// Their name to show.
  final String name;
  /// A link to their picture.
  final String avatar;
  /// Anything else the app keeps of them.
  final Map<String, Object?> extra;
}
