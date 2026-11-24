import '../models/chat_person.dart';

/// Who people are (a name, a picture, and whatever else the app needs), asked only at the moment one is needed where
/// the app can't draw them itself: a push's sender. The inbox carries none; the app draws its rows' people.
abstract class ChatPeople {
  /// For subclasses.
  const ChatPeople();

  /// [id] as the app knows them now; null when it can't tell. Read only when it must (the app's own cache).
  Future<ChatPerson?> person(String id);
}
