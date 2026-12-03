# flutter_chat

Chat logic for any Flutter app and any server: an inbox, chats on a stack, sending through an outbox, members,
blocks and reports, behind one entry, `Messaging.i`. No screens: your app draws everything and listens to the
package's state (`ValueListenable`s). Every call returns a typed result and never throws.

## Use

```dart
import 'package:flutter_chat/flutter_chat.dart';

await Messaging.init(MessagingConfig(
  remote: myServer,          // your ChatRemote (Firebase, your own server…)
  files: myFiles,            // your ChatFiles
  local: myPhoneStore,       // a ChatLocal that lasts (the default keeps memory only)
  middleware: [MyChecks()],  // change or stop messages, read receipts, errors, events
));
await Messaging.i.login(userId);

final inbox = Messaging.i.inbox;           // inbox.chats, inbox.unread, more(), pin, mute, flag, hide
final chat = (await Messaging.i.start(const Thread('otherUserId'))).value!;   // or Group([...], title: '…')
final sent = await chat.send(const TextMessage('Hi'));                        // SendDone, SendQueued, SendRefused, SendInvalid
chat.messages.addListener(() => draw(chat.messages.value));
Messaging.i.deactivate(chat);              // off the stack; the one under it is on top again

// The app's own chat page, from anywhere (a list, a match, a notification), once MessagingConfig(screens: …) is given:
await Messaging.i.open(chat.id);           // shown over whatever shows; already shown, brought to the front
Messaging.i.close(chat.id);                // gone, back to the page under it

await Messaging.i.block(userId);           // blocks(), unblock()
await Messaging.i.report([ChatReport(threadId: chat.id, reasons: ['spam'])]);
await Messaging.i.wake();                  // the connection is back
await Messaging.i.logout();
```

Messages are `TextMessage` (with mentions), `ImageMessage`, `AudioMessage`, `VideoMessage`, `MediaMessage`,
`LinkMessage` and `CustomMessage`. A `MediaMessage` carries photos and videos together in one message, in the
order picked (`MediaItem.image(file)`, `MediaItem.video(file, secs: …, thumb: …)`), with a caption; an app may
send it or keep sending `ImageMessage` and `VideoMessage`, and each kind shows as its own. On a message: `chat.edit`, `unsend`, `react`, `unreact`; replies in a thread with
`send(…, root: id)` and `chat.replies(id)`. Live: `chat.receipts` (each member's delivered and seen),
(typing is typing_kit's and presence is presence_kit's, not here). Also `chat.pin`,
`unpin` and `pinned`; `chat.forward(id, toThreadId)`; disappearing messages with `send(…, expires: duration)`;
search with `Messaging.i.search(text)` (this phone) or `search(text, server: true)`. Pictures carry `width`,
`height` and `blurhash` in their `ChatFile`.

A runnable example on the in-memory defaults is in `example/main.dart`.

## End-to-end encryption

Give `MessagingConfig(cipher: MyCipher())`, your own `ChatCipher` (your keys and scheme): a covered chat's
messages reach the server only as `SealedMessage`s. Encrypt files in your `ChatFiles` if you need them sealed too.

## Pushes

Your server sends a push when a message is kept, with `ChatPush(...).toData()` as its data (which chat, which
message, its seq; never its words). On the phone:

```dart
await Messaging.i.token(deviceId, pushToken);           // again whenever the token changes
final notice = (await Messaging.i.push(message.data)).value;   // also in a background handler, once logged in
if (notice != null && notice.show) showNotification(notice.message, mentioned: notice.mentioned);
```

## Your server, files and phone store

The package has no external dependency: your app builds each of them as a delegate (`ChatRemote`, `ChatFiles`,
`ChatLocal`, `ChatNotifier`, `ChatBlocks`, `ChatReports`) on whatever it uses, and proves it with the contracts'
reference tests:

```dart
import 'package:flutter_chat/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Your test library's own functions: flutter_chat depends on none.
const runner = ContractRunner(group: group, test: test, setUp: setUp, expect: expect);

void main() {
  testChatRemote('MyServer', () async => ChatContract(users: ids, remoteOf: (user) => myRemoteFor(user)), runner: runner);
  testChatFiles('MyFiles', () async => FilesContract(threadId: id, members: two, outsider: other, filesOf: myFilesFor, sample: aFile), runner: runner);
  testChatLocal('MyStore', () => MyStore.empty(), runner: runner);
}
```

The remote contract orders messages by a server-given `seq` (a chat asks only for what it lacks) and keeps the
same message once, even sent twice at once. `MemoryRemote`, `MemoryFiles` and `MemoryLocal` keep everything in
memory, for tests and trying it out.

## Tests

`flutter test` in this folder.
