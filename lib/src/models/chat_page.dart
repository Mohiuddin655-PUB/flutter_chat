/// One page of a longer list: its [items], and where the next one starts ([next]; null at the end).
class ChatPage<T> {
  /// [items], and where the next page starts ([next]; null: no more).
  const ChatPage(this.items, {this.next});

  /// Nothing, and no more.
  const ChatPage.empty() : items = const [], next = null;

  /// This page's items.
  final List<T> items;
  /// Where the next page starts; null when there is none.
  final String? next;

  /// Whether this is the last page.
  bool get last => next == null;
}
