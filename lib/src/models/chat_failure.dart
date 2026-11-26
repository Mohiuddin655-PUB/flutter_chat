/// Why something didn't happen.
enum ChatFailure {
  /// Not signed in, or [Messaging.init] not called yet.
  signedOut,

  /// Not there (a thread, a message, a member).
  notFound,

  /// The server said no (its rules), or the user isn't a member.
  refused,

  /// The thread is closed: nothing can be written in it.
  closed,

  /// One of the people blocked the other.
  blocked,

  /// The server can't be reached, or it took too long.
  unreachable,

  /// What was given isn't right (empty, too long, too many, a bad id).
  invalid,

  /// The adapter or server doesn't do this.
  unsupported,

  /// The user stopped it.
  canceled,

  /// The server refused what it holds as not allowed (an adult photo): it is taken away, never tried again.
  inappropriate,

  /// Anything else; the middleware's onError was told.
  unknown,
}
