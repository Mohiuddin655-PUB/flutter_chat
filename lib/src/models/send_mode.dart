/// Who keeps a message. Both keep the same data, so the mode can change at any time, even between two tries of one
/// message.
enum SendMode {
  /// The phone writes it itself, and the server's rules check it.
  app,

  /// It goes through the server, which checks and writes it.
  server,
}
