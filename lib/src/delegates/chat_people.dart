import '../models/chat_person.dart';

/// Who people are (a name, a picture, and whatever else the app shows): the inbox and pushes carry them.
abstract class ChatPeople {
  /// For subclasses.
  const ChatPeople();

  /// Each of [ids] the app knows (one it can't tell is left out); read only when it must (the app's own cache).
  Future<Map<String, ChatPerson>> people(List<String> ids);
}
