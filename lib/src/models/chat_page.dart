/// One page of a longer list: its [items], and where the next one starts ([next]; null at the end).
class ChatPage<T> {
  const ChatPage(this.items, {this.next});

  const ChatPage.empty() : items = const [], next = null;

  final List<T> items;
  final String? next;

  bool get last => next == null;
}
