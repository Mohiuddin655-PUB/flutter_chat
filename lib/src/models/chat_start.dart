/// What to start: a [Thread] with one other person (their one chat, found or made), or a [Group]. Messaging's start
/// decides by which one it gets.
sealed class ChatStart {
  const ChatStart();
}

/// The user's one chat with [user]: the same one whoever starts it, however often.
final class Thread extends ChatStart {
  /// The user's one thread with [user].
  const Thread(this.user);

  /// The other person.
  final String user;
}

/// A new group of the user and [members], called [title]; the user is its owner.
final class Group extends ChatStart {
  /// A new group of the user and [members], called [title].
  const Group(this.members, {this.title = ''});

  /// Everyone else in it.
  final List<String> members;
  /// Its name.
  final String title;
}
