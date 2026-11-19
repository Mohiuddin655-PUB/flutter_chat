# flutter_chat

Chat logic for any Flutter app and any server: an inbox, chats on a stack, sending through an outbox, members,
blocks and reports, behind one entry, `Messaging.i`. No screens: your app draws everything and listens to the
package's state (`ValueListenable`s). Every call returns a typed result and never throws.

## Use

```dart
import 'package:flutter_chat/flutter_chat.dart';

await Messaging.i.init(MessagingConfig(
  remote: myServer,          // a ChatRemote: flutter_chat_firebase, or your own
  files: myFiles,            // a ChatFiles
  local: myPhoneStore,       // a ChatLocal that lasts (the default keeps memory only)
  middleware: [MyChecks()],  // change or stop messages, read receipts, errors, events
));
await Messaging.i.login(userId);

final inbox = Messaging.i.inbox;           // inbox.chats, inbox.unread, more(), pin, mute, flag, hide
final chat = (await Messaging.i.start(const Thread('otherUserId'))).value!;   // or Group([...], title: '…')
final sent = await chat.send(const TextMessage('Hi'));                        // SendDone, SendQueued, SendRefused, SendInvalid
chat.messages.addListener(() => draw(chat.messages.value));
Messaging.i.close(chat);                   // off the stack; the one under it is on top again

await Messaging.i.block(userId);           // blocks(), unblock()
await Messaging.i.report([ChatReport(threadId: chat.id, reasons: ['spam'])]);
await Messaging.i.wake();                  // the connection is back
await Messaging.i.logout();
```

Messages are `TextMessage`, `ImageMessage`, `AudioMessage`, `VideoMessage`, `LinkMessage` and `CustomMessage`.

## Servers

The package speaks only the `ChatRemote` contract (messages ordered by a server-given `seq`, so a chat asks only for
what it lacks). An adapter keeps it for one kind of server and proves it with `flutter_chat_testing`.
`MemoryRemote` is a whole server in memory, for tests and trying it out.

## Tests

`flutter test` in this folder.
