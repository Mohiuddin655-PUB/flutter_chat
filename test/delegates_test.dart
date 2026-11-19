import 'dart:async';

import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const me = '1001', you = '1002';

class FakeUser extends ChatUser {
  final controller = StreamController<String?>.broadcast();
  String? now;

  @override
  String? get id => now;
  @override
  Stream<String?> get changes => controller.stream;

  void sign(String? id) {
    now = id;
    controller.add(id);
  }
}

class FakePeople extends ChatPeople {
  int asked = 0;

  @override
  Future<Map<String, ChatPerson>> people(List<String> ids) async {
    asked++;
    return {for (final id in ids) id: ChatPerson(id: id, name: 'Person $id', extra: {'cover': 'c$id'})};
  }
}

class FakeNotifier extends ChatNotifier {
  final shown = <ChatNotice>[];
  final uploads = <int>[];

  @override
  Future<void> show(ChatNotice notice) async => shown.add(notice);
  @override
  Future<void> uploading(List<OutboxItem> items, Map<String, double> progress) async => uploads.add(items.length);
}

void main() {
  late MemoryRemote remote;
  late FakeUser user;
  late FakePeople people;
  late FakeNotifier notifier;

  setUp(() async {
    remote = MemoryRemote();
    user = FakeUser()..now = me;
    people = FakePeople();
    notifier = FakeNotifier();
    await Messaging.i.init(MessagingConfig(remote: remote, user: user, people: people, notifier: notifier));
  });

  test('the package follows who is signed in by itself', () async {
    expect(Messaging.i.user, me);
    user.sign(null);
    await settle();
    expect(Messaging.i.user, isNull);
    user.sign(you);
    await settle();
    expect(Messaging.i.user, you);
  });

  test('inbox rows carry their person, asked once until a refresh', () async {
    await remote.pair(you, me);
    await settle();
    final row = Messaging.i.inbox.chats.value.single;
    expect(row.person?.name, 'Person $you');
    expect(row.person?.extra['cover'], 'c$you');
    final asked = people.asked;
    await remote.send(Message(id: ChatIds.next(), threadId: row.threadId, from: you, at: DateTime.now(), content: const TextMessage('x')), [me, you]);
    await settle();
    expect(people.asked, asked);
    await Messaging.i.inbox.refresh();
    expect(people.asked, greaterThan(asked));
  });

  test('a push to show reaches the notifier, with its person', () async {
    final thread = (await remote.pair(you, me)).value!;
    await settle();
    final m = (await remote.send(Message(id: ChatIds.next(), threadId: thread.id, from: you, at: DateTime.now(), content: const TextMessage('hi')), [me, you])).value!;
    await Messaging.i.push(ChatPush(threadId: thread.id, messageId: m.id, seq: m.seq).toData());
    expect(notifier.shown.single.person?.name, 'Person $you');
  });

  test('files on their way are told to the notifier, and drain waits for the outbox', () async {
    final chat = (await Messaging.i.start(const Thread(you))).value!;
    remote.reachable = false;
    await chat.send(const ImageMessage([ChatFile(local: '/p.jpg', type: 'image/jpeg')]));
    expect(notifier.uploads.last, 0);
    expect(await Messaging.i.drain(timeout: const Duration(milliseconds: 50)), isFalse);
    remote.reachable = true;
    await Messaging.i.wake();
    expect(await Messaging.i.drain(timeout: const Duration(seconds: 1)), isTrue);
  });
}
