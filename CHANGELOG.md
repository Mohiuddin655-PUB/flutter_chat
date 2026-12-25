## 6.0.1

- Fixed: chats missing from the middle of the inbox. After a time away the changes were read since the newest row kept,
  which the live page could already have moved past them (more than a page changed, or the first sync failed). How far
  every change was read is now remembered on its own, and only a sync that ended moves it. A phone that doesn't know it
  yet reads every row once, which fills what it missed.
- A sync or a page that failed, or was asked while another read was on the way, is done once the server is heard again,
  so the list doesn't stop before its end.

## 6.0.0

- Fixed: older chats went from the inbox, and were forgotten on the phone, when the server left a row out of the newest
  page: fewer rows than asked was taken for the whole inbox. Now only the server says so (ChatPage.next is null), and a
  page with nothing new is read past. Whether every row is kept is remembered under a new name, so a phone that lost its
  older chats reads them again.
- Breaking, for a ChatRemote: watchInbox gives a ChatPage each time, and inboxChanged a ChatPage, with `after` for the
  page after it.

## 5.8.0

- UnknownMessage: a message of a kind this version doesn't know (a newer app sent it) is kept as it came instead of
  dropped, so it keeps its place in the chat and the app can say an update shows it. One with a target is an event on
  another message: silent, and applied to nothing.

## 5.7.1

- Chat.send takes an optional id: a message the app already shows as its own (one held before it went) goes as that
  same message, so it isn't shown again as a new one; sent twice, it is still one.

## 5.7.0

- Whether every inbox row is kept is remembered under a new name, so a phone that took a short page for the end
  reads on past it once more.
- InboxEntry.clearedSeq: the user deleted the chat for themselves up to that seq, as messengers do. Its row isn't
  shown until a newer message comes (InboxEntry.cleared); the chat never fetches, keeps or shows what is up to it,
  and search leaves it out; a phone that hears of it drops its own copy. The others keep theirs. Inbox.cleared
  does it on this phone at once (the app writes it on the user's own row).
- Inbox.hidden: the rows kept but not shown (hidden, or cleared with nothing newer), newest first, so an app can
  search every chat.

## 5.6.3

- InboxEntry.hiddenSeq: a message the user deleted for themselves, kept on their own row, and lastHidden when it is
  the last shown one, so every phone of theirs can say so in the inbox.

## 5.6.2

- An open chat's live watch, when it fails, backs off as the inbox's does (1 s, doubling up to a minute, give or
  take a fifth) instead of every 5 s; both share one Backoff.

## 5.6.1

- The inbox's live watch, when it fails, tries again after 1 s, then twice as long each time up to a minute (give or
  take a fifth), instead of every 5 s; a row heard starts it over.

## 5.6.0

- The inbox never reads every row again: sync reads only the rows changed and removed since (every change to a row
  says when it was made), and a phone away longer than removed marks are kept (30 days) starts again from the newest
  page. Old removed marks are let go once a day.

## 5.5.1

- Inbox paging fixes: a scrolled page is added (it was left out as older than the kept rows); kept rows past
  ChatLimits.inboxKept are let go only as a session starts, and saved before going on, so a second start never takes the
  inbox for all read; the daily check says rows are left when it stops before the end.

## 5.5.0

- The inbox is kept on the phone as messengers keep it at any size: the newest rows down to the oldest read so far,
  at most ChatLimits.inboxKept (500; pinned ones on top), the oldest let go first. A launch reads only the newest page;
  scrolling reads the page after the oldest kept, once (where it ended is remembered), never every row.
- The daily check reads again only the kept rows, not the whole inbox.
- ChatRemote.inboxAfter: where the page after a row starts, so paging goes on from the rows kept.

## 5.4.2

- Inbox.refresh never reads every row: only the newest page listened to again and the rows changed or removed
  since the newest kept. Every row is read only by sync, in the background (a launch, back to the front, back online).

## 5.4.1

- Inbox.refresh (a pull to refresh) reads only the rows changed or removed since the newest kept, as sync does, instead
  of every row a page at a time; every row only when sync would read them all (the first time, then once a day).

## 5.4.0

- Messaging.sendTo: a message sent to one of the user's chats without opening it (like a forward's target), so a
  share from another app doesn't mark that chat read or tell it opened.

## 5.3.0

- InboxEntry.lastSeq: the last shown message's seq, which an event (an edit, an unsend, a reaction) doesn't move, so
  seenBy (and InboxEntry.shownSeq) still hold after one. Kept only while the row's lastAt is its at: 0 on an older
  row, or after a message from an app that doesn't keep it, and seq is used.
- InboxEntry.react and reactFrom: a reaction on the last shown message, kept until the next message.

## 5.2.0

- MediaMessage (kind `media`): photos and videos together in one message, each a MediaItem of its own kind (a
  video with its length and still), with a caption. ImageMessage and VideoMessage stay as they are.

## 5.1.0

- Message.labels: what the sender's phone found in a message (the app's own names), kept with it as `labels`.

## 5.0.0

- Typing leaves the package: Chat.typing and Chat.type, and ChatRemote.typing and watchTyping, are gone. Who is
  typing is typing_kit's.

## 4.0.0

- Presence leaves the package: Messaging.i.online, offline and presence, ChatRemote.presence and watchPresence,
  and ChatPresence are gone. Who is online is presence_kit's.

## 3.1.0

- ChatPeople.known: who people are for the inbox's list, where one the app has kept will do (people unless the app
  says otherwise). A push that is shown asks ChatPeople.people each time, so it names the sender as they are now.

## 3.0.0

- ChatLocal.changeOutbox: the outbox changed as the store keeps it now, read and written at once. Every outbox change
  goes through it, so the app and its background job no longer write their own whole list over each other's (which
  lost new messages and brought back sent ones).
- A runner that takes the lease reads the kept outbox again before it sends.

## 2.0.0

- The contracts (testChatRemote, testChatFiles, testChatLocal) take a ContractRunner made of the app's own test
  functions, so flutter_chat no longer depends on flutter_test (only its own tests do).
- A LICENSE: proprietary, for Techpek's own apps only.

## 1.1.3

- Messaging.i.login asked again for the same user while a login runs gives that login, done once the outbox is
  loaded (a background job's drain no longer finds it empty).
- The outbox asks ChatNotifier.schedule as soon as a message is kept to send, not only after a try fails: the app may
  be gone before the send ends.

## 1.1.2

- A phone store (ChatLocal) that fails to read never stops a login, an open chat or a push: what it can't give is
  taken as empty (the server fills it), and onError is told.

## 1.1.1

- The inbox asks again, after 5 s, for people its ChatPeople couldn't tell (the call failed, offline say), instead
  of waiting for the row to change.

## 1.1.0

- Search (this phone's and the server's) finds what the chat shows: an edit's new words, never an unsent, expired
  or event message. The phone keeps each message as it now shows (Message.searchable).
- An unsent message keeps neither its words nor its files: its content becomes RemovedMessage, on this phone too.
- A disappearing message's words never wait in an inbox row (the remote contract checks it).
- Chats found for a forward are kept within ChatLimits.open, like closed ones.
- Every method is on Messaging and Chat themselves (no extensions), so `show Messaging` keeps them all.
- The package's own analysis_options: strict casts, inference and raw types, docs on every public member, typed
  catches; the in-memory watches close their streams.

## 1.0.0

- Pins: chat.pin, unpin and pinned (PinMessage, shown to every member).
- Forwards: chat.forward(id, to), marked Message.forwarded; files already up copied on the server (ChatFiles.copy).
- Disappearing messages: send(…, expires:), Message.expiresAt; gone from the view and the phone at their time.
- ChatFile.width, height and blurhash, so a picture's place and blur show before it loads.
- Server search: ChatRemote.search and Messaging.i.search(…, server: true) (unsupported where the server can't).
- Contracts: forward marks and expiry kept by the server, search, and file copies.
- An example app (example/main.dart) on the in-memory defaults.
- Large files split into parts; the API is unchanged.

## 0.9.0

- Messaging.init (static): the one setup call, made once by the app (was Messaging.i.init).

- MessagingConfig.user (ChatUser): the package logs whoever is signed in in and out by itself.
- MessagingConfig.people (ChatPeople): inbox rows (InboxEntry.person) and pushes (ChatNotice.person) carry who
  people are; each asked once until a refresh.
- ChatNotifier.uploading (the messages whose files go up, and how far) and ChatNotifier.show (a push the package
  decided to show).
- Messaging.i.drain: until nothing waits to go (a background job's run).

## 0.8.0

- Messaging.i.create (a thread or group found or made, not opened) and Messaging.i.end (closed for everyone, not
  opened); Messaging.i.waiting and uploads (what the outbox holds, and how far its files are).
- ChatLocal.keepFile and dropFile: a message's files are copied where they last until sent, then dropped; an app's
  own store must add them.
- The inbox is one object across logins, so what listens to it keeps hearing it.

## 0.7.0

- End-to-end encryption hook: MessagingConfig.cipher (an app's ChatCipher). A covered chat's messages are sealed
  just before they go (SealedMessage: the server reads no words, only whether it is a silent event) and opened as
  they come; one that can't be opened stays sealed. The phone keeps them open (search works).
- ChatLimits.sealed.
- The user's own sent message shows in the chat at once, never missing between the outbox and the chat.

## 0.6.0

- Pushes: Messaging.i.token (this phone's push address, dropped at logout) and Messaging.i.push (a push's message
  fetched onto the phone, in a background engine too, with whether to show it and whether it names the user).
- ChatPush: the keys an app's server puts in a push's data (no words: the phone fetches them); ChatNotice.
- ChatRemote.device; testChatRemote covers it.
- An open chat's catching up is shared: asked twice at once, it runs once.

## 0.5.0

- Events on messages, kept by seq like any message and silent for the inbox: Chat.edit, unsend, react, unreact
  (EditMessage, UnsendMessage, ReactionMessage); a chat shows each message with its edit, unsent mark and
  reactions. Only a message's sender edits or unsends it.
- Reply threads (send(…, root:), Chat.replies) and mentions (TextMessage.mentions, ChatLimits.mentions).
- Per-member receipts (Chat.receipts: delivered and seen), typing (Chat.typing, Chat.type) and presence
  (Messaging.i.online, offline, presence).
- ChatRemote: silent messages move only the rows' seq; deliver, watchReceipts, typing, watchTyping, presence,
  watchPresence. An app's own server must add them; testChatRemote covers them.
- An open chat fetches what came between catching up and listening, where before it could miss it.

## 0.4.0

- ChatLocal: removeMessages, forget (a whole chat) and search; an app's own store must add them.
- Messaging.i.search: the messages this phone kept whose words hold a text, newest first (ChatLimits.found).
- A row the server no longer gives (the user left or was taken out, the chat was wiped) leaves the inbox, and the
  phone forgets that chat; leaving a group forgets it too.
- testChatLocal: a long history page by page, removing and forgetting, and search.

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
