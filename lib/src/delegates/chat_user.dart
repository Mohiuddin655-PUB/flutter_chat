/// Who is signed in, as the app knows it: the package logs them in and out by itself.
abstract class ChatUser {
  /// For subclasses.
  const ChatUser();

  /// The signed-in user's id now (null: nobody).
  String? get id;

  /// Each time it changes.
  Stream<String?> get changes;
}
