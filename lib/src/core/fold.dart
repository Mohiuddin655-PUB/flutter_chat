import '../models/message.dart';
import '../models/message_content.dart';

/// [raw] messages and their events (edits, unsends, reactions, pins), oldest first, as a chat shows them: each event
/// applied to its message, in seq order (ones still going last, by when they were written). Only a message's sender
/// edits or unsends it; an unsent one is edited no more. An event whose message isn't here yet waits in [raw] and
/// applies once it is.
List<Message> fold(Iterable<Message> raw) {
  final sorted = [...raw]..sort(_order);
  final shown = <String, Message>{};
  for (final m in sorted) {
    final content = m.content;
    if (!content.silent) {
      shown[m.id] = m;
      continue;
    }
    final target = shown[content.target];
    if (target == null) continue;
    shown[target.id] = switch (content) {
      EditMessage(content: final edited) when m.from == target.from && !target.unsent => target.copyWith(content: edited, editedAt: m.at),
      UnsendMessage() when m.from == target.from => target.copyWith(unsent: true, content: const RemovedMessage()),
      ReactionMessage(:final emoji, :final add) => target.copyWith(reactions: _react(target.reactions, emoji, m.from, add)),
      PinMessage(:final pin) when !target.unsent => target.copyWith(pinned: pin),
      _ => target,
    };
  }
  return [...shown.values];
}

/// [fresh] and, for each event among them, its message as it now shows (from [known]): what the phone keeps, so an
/// edit's old words and an unsent message's are found no more.
List<Message> settled(List<Message> fresh, Iterable<Message> known) {
  final targets = {for (final m in fresh) ?m.content.target};
  if (targets.isEmpty) return fresh;
  final all = {for (final m in [...known, ...fresh]) m.id: m};
  return [...fresh, for (final m in fold(all.values)) if (targets.contains(m.id)) m];
}

int _order(Message a, Message b) {
  if (a.seq > 0 && b.seq > 0) return a.seq.compareTo(b.seq);
  if (a.seq > 0) return -1;
  if (b.seq > 0) return 1;
  return a.at.compareTo(b.at);
}

Map<String, Set<String>> _react(Map<String, Set<String>> was, String emoji, String who, bool add) {
  final next = {for (final MapEntry(:key, :value) in was.entries) key: {...value}};
  final people = next[emoji] ??= {};
  add ? people.add(who) : people.remove(who);
  if (people.isEmpty) next.remove(emoji);
  return next;
}
