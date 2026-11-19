/// What the user set on their own inbox, kept only on their phone: pinned, muted (until when; null for good),
/// flagged as unread, and hidden rows.
class InboxMarks {
  /// What the user set on their rows.
  const InboxMarks({this.pinned = const {}, this.muted = const {}, this.flagged = const {}, this.hidden = const {}});

  /// Rows shown above the others.
  final Set<String> pinned;
  /// Muted rows, each until when (for good when null).
  final Map<String, DateTime?> muted;
  /// Rows shown as unread until opened.
  final Set<String> flagged;
  /// Rows hidden until their next message.
  final Set<String> hidden;

  /// Whether [id] is muted at [now].
  bool isMuted(String id, DateTime now) => muted.containsKey(id) && (muted[id] == null || muted[id]!.isAfter(now));

  /// The same marks with what is given changed.
  InboxMarks copyWith({Set<String>? pinned, Map<String, DateTime?>? muted, Set<String>? flagged, Set<String>? hidden}) => InboxMarks(
    pinned: pinned ?? this.pinned,
    muted: muted ?? this.muted,
    flagged: flagged ?? this.flagged,
    hidden: hidden ?? this.hidden,
  );

  /// As this phone keeps them.
  Map<String, Object?> toJson() => {
    'pinned': [...pinned],
    'muted': {for (final MapEntry(:key, :value) in muted.entries) key: value?.millisecondsSinceEpoch},
    'flagged': [...flagged],
    'hidden': [...hidden],
  };

  /// [value] as marks; none when anything isn't right.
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
