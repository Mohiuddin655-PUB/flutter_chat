part of 'inbox.dart';

/// What the user sets on [Inbox]'s rows, kept on this phone only: pinned, muted, flagged unread, hidden.
mixin _InboxMarking {
  ChatSession? get _s;
  ValueNotifier<InboxMarks> get _marks;
  Future<void> _show();

  /// Shown above the others.
  Future<void> pin(String id) => _mark(_marks.value.copyWith(pinned: {..._marks.value.pinned, id}));

  /// Not shown above the others any more.
  Future<void> unpin(String id) => _mark(_marks.value.copyWith(pinned: {..._marks.value.pinned}..remove(id)));

  /// Muted until [until] (for good when null): no notification, and not counted in [unread].
  Future<void> mute(String id, {DateTime? until}) => _mark(_marks.value.copyWith(muted: {..._marks.value.muted, id: until}));

  /// Notified and counted again.
  Future<void> unmute(String id) => _mark(_marks.value.copyWith(muted: {..._marks.value.muted}..remove(id)));

  /// Shown as unread again, until the chat is opened.
  Future<void> flag(String id) => _mark(_marks.value.copyWith(flagged: {..._marks.value.flagged, id}));

  /// Not shown as unread any more (opened).
  Future<void> unflag(String id) =>
      _marks.value.flagged.contains(id) ? _mark(_marks.value.copyWith(flagged: {..._marks.value.flagged}..remove(id))) : Future.value();

  /// Off this user's inbox (nothing on the server), until its next message.
  Future<void> hide(String id) => _mark(_marks.value.copyWith(hidden: {..._marks.value.hidden, id}));

  Future<void> _mark(InboxMarks marks) async {
    final s = _s;
    if (s == null) return;
    _marks.value = marks;
    await quietly(s.config, 'inbox marks', () => s.config.local.saveMarks(s.uid, marks));
    await _show();
  }
}
