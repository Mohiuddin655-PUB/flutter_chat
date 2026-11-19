## 0.3.0

- One package: the contracts' reference tests are in `package:flutter_chat/testing.dart` (testChatRemote,
  testChatFiles, testChatLocal); flutter_chat_testing and flutter_chat_firebase are gone (each app builds its own
  server, files and store).
- The remote contract: the same message sent twice at once is kept once.
- A retry waits a little more or less each time (jitter); Message.copyWith takes at; MemoryFiles says notFound for a
  file that is gone.

## 0.2.0

- ChatLocal: lease and release, so only one runner (the app or its background job) sends an account's outbox at a
  time (MessagingConfig.runner). An app's own ChatLocal must add them.
- ChatLimits.uploads: files of one message going up at once (default 1).
- The outbox runs again at once when woken while it runs, and a send waiting for another runner says it is queued.

## 0.1.0

- Messaging.i: init, login, logout, wake, start (Thread or Group), open, close, stack, block, unblock, blocks,
  report, wipe, events.
- Inbox, Chat and an outbox that keeps the order, waits offline and keeps refused messages for a retry.
- The ChatRemote contract and every delegate, each with an in-memory default.
