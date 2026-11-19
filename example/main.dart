// A whole chat on the in-memory server: the inbox, a chat, sending, pinning and a disappearing message. Swap
// MemoryRemote, MemoryFiles and MemoryLocal for your own server, files and phone store.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_chat/flutter_chat.dart';

const me = '1001', friend = '1002';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final server = MemoryRemote();
  await Messaging.init(MessagingConfig(remote: server));
  await Messaging.i.login(me);
  // The friend writes first, straight on the server, as their phone would.
  final thread = (await Messaging.i.create(const Thread(friend))).value!;
  await server.send(Message(id: ChatIds.next(), threadId: thread.id, from: friend, at: DateTime.now(), content: const TextMessage('Hi!')), thread.members);
  runApp(const MaterialApp(home: InboxPage()));
}

class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chats')),
    body: ValueListenableBuilder(
      valueListenable: Messaging.i.inbox.chats,
      builder: (context, rows, _) => ListView(
        children: [
          for (final row in rows)
            ListTile(
              title: Text(row.partner ?? row.title),
              subtitle: Text(row.preview),
              trailing: row.unread > 0 ? Badge(label: Text('${row.unread}')) : null,
              onTap: () async {
                final chat = (await Messaging.i.open(row.threadId)).value;
                if (chat != null && context.mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPage(chat)));
              },
            ),
        ],
      ),
    ),
  );
}

class ChatPage extends StatefulWidget {
  const ChatPage(this.chat, {super.key});

  final Chat chat;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _field = TextEditingController();
  bool _disappearing = false;

  Chat get chat => widget.chat;

  void _send() {
    final text = _field.text.trim();
    if (text.isEmpty) return;
    _field.clear();
    unawaited(chat.send(TextMessage(text), expires: _disappearing ? const Duration(seconds: 10) : null));
  }

  @override
  void dispose() {
    _field.dispose();
    Messaging.i.close(chat);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(friend),
      actions: [IconButton(icon: Icon(_disappearing ? Icons.timer : Icons.timer_off), onPressed: () => setState(() => _disappearing = !_disappearing))],
    ),
    body: Column(
      children: [
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: chat.messages,
            builder: (context, messages, _) => ListView(
              children: [
                for (final m in messages)
                  ListTile(
                    title: Text(m.unsent ? '(unsent)' : m.content.words),
                    subtitle: Text([if (m.from == me) m.status.name, if (m.pinned) 'pinned', if (m.expiresAt != null) 'disappears'].join(' · ')),
                    onLongPress: () => unawaited(m.pinned ? chat.unpin(m.id) : chat.pin(m.id)),
                  ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: chat.typing,
          builder: (context, typing, _) => typing.isEmpty ? const SizedBox.shrink() : const Text('typing…'),
        ),
        Row(
          children: [
            Expanded(child: TextField(controller: _field, onChanged: (_) => chat.type(), onSubmitted: (_) => _send())),
            IconButton(icon: const Icon(Icons.send), onPressed: _send),
          ],
        ),
      ],
    ),
  );
}
