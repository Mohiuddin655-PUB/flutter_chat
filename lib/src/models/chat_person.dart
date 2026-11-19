/// Someone as the app shows them: their [name] and [avatar], and anything else of the app's own ([extra]).
class ChatPerson {
  const ChatPerson({required this.id, this.name = '', this.avatar = '', this.extra = const {}});

  final String id;
  final String name;
  final String avatar;
  final Map<String, Object?> extra;
}
