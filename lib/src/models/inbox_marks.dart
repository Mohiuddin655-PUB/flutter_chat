/// What the user set on their own inbox, kept only on their phone: pinned, muted (until when; null for good),
/// flagged as unread, and hidden rows.
class InboxMarks {
  const InboxMarks({this.pinned = const {}, this.muted = const {}, this.flagged = const {}, this.hidden = const {}});

  final Set<String> pinned;
  final Map<String, DateTime?> muted;
  final Set<String> flagged;
  final Set<String> hidden;

  bool isMuted(String id, DateTime now) => muted.containsKey(id) && (muted[id] == null || muted[id]!.isAfter(now));

  InboxMarks copyWith({Set<String>? pinned, Map<String, DateTime?>? muted, Set<String>? flagged, Set<String>? hidden}) => InboxMarks(
    pinned: pinned ?? this.pinned,
    muted: muted ?? this.muted,
    flagged: flagged ?? this.flagged,
    hidden: hidden ?? this.hidden,
  );

  Map<String, Object?> toJson() => {
    'pinned': [...pinned],
    'muted': {for (final MapEntry(:key, :value) in muted.entries) key: value?.millisecondsSinceEpoch},
    'flagged': [...flagged],
    'hidden': [...hidden],
  };

  static InboxMarks parse(Object? value) {
    if (value is! Map) return const InboxMarks();
    Set<String> ids(Object? v) => {if (v is List) ...v.whereType<String>()};
    final muted = value['muted'];
    return InboxMarks(
      pinned: ids(value['pinned']),
      muted: {
        if (muted is Map)
          for (final MapEntry(:key, :value) in muted.entries)
            if (key is String && (value == null || value is int)) key: value == null ? null : DateTime.fromMillisecondsSinceEpoch(value as int),
      },
      flagged: ids(value['flagged']),
      hidden: ids(value['hidden']),
    );
  }
}
