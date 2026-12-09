/// The package's limits; each one an app may change in its config.
class ChatLimits {
  /// The package's limits; each one left out is its default.
  const ChatLimits({
    this.text = 4000,
    this.files = 10,
    this.page = 100,
    this.recent = 50,
    this.inbox = 30,
    this.inboxKept = 500,
    this.members = 30,
    this.blocks = 30,
    this.open = 20,
    this.uploads = 1,
    this.found = 50,
    this.mentions = 50,
    this.sealed = 65536,
    this.title = 100,
    this.reasons = 10,
    this.note = 1000,
    this.timeout = const Duration(seconds: 10),
    this.uploadTimeout = const Duration(minutes: 3),
  });

  /// Characters in a message's text.
  final int text;

  /// Files in one message.
  final int files;

  /// Messages read from the server at a time.
  final int page;

  /// The newest messages a server keeps apart, so a chat catches up with no page read.
  final int recent;

  /// Inbox rows, members and blocked people read at a time.
  final int inbox;

  /// Inbox rows kept on the phone at most (pinned ones on top), the oldest let go first and read again when scrolled to.
  final int inboxKept;
  /// Members a page.
  final int members;
  /// Blocked people a page.
  final int blocks;

  /// Characters a sealed message's data takes at most.
  final int sealed;

  /// People one message names at most.
  final int mentions;

  /// Messages a search gives at most.
  final int found;

  /// Files of one message going up at once.
  final int uploads;

  /// Chats kept in memory once closed (the least used goes first).
  final int open;

  /// Characters in a group's title, reasons in one report, and characters in a report's note.
  final int title;
  /// Reasons in a report at most.
  final int reasons;
  /// Characters of a report's note at most.
  final int note;

  /// How long one call to a delegate may take.
  final Duration timeout;

  /// How long one file's upload may take (a video is made light first, then goes up): longer than [timeout].
  final Duration uploadTimeout;
}
