import 'dart:async';

import 'contract_runner.dart';

import '../delegates/chat_files.dart';
import '../ids.dart';
import '../models/chat_failure.dart';
import '../models/chat_file.dart';

/// Two members of a chat and someone outside it, each with their own [ChatFiles], and a file on this phone to send.
class FilesContract {
  /// A chat's two [members] and an [outsider], each with their own files.
  const FilesContract({required this.threadId, required this.members, required this.outsider, required this.filesOf, required this.sample, this.secured = true});

  /// A chat the members are in (the files' rules read it).
  final String threadId;
  /// The chat's two members.
  final List<String> members;
  /// Someone not in the chat.
  final String outsider;
  /// A user's own files, signed in as them.
  final ChatFiles Function(String user) filesOf;

  /// A file on this phone (a small one).
  final FutureOr<ChatFile> Function() sample;

  /// Whether the server lets only the members read a file (false for one with no rules, as in memory).
  final bool secured;
}

/// Every case of [ChatFiles]'s contract, against what [make] gives for each test.
void testChatFiles(String name, FutureOr<FilesContract> Function() make, {required ContractRunner runner}) {
  final ContractRunner(:group, :test, :setUp, :expect) = runner;
  group('$name keeps the ChatFiles contract', () {
    late FilesContract c;
    setUp(() async => c = await make());

    Future<ChatFile> put({String? messageId, int n = 0, void Function(double)? progress}) async {
      final sent = await c.filesOf(c.members[0]).put(
        await c.sample(),
        threadId: c.threadId,
        messageId: messageId ?? ChatIds.next(),
        n: n,
        sender: c.members[0],
        members: c.members,
        progress: progress,
      );
      expect(sent.ok, true, reason: 'put failed: ${sent.failure}');
      return sent.value!;
    }

    test('a file goes up, says how far, and both members get a link', () async {
      final seen = <double>[];
      final up = await put(progress: seen.add);
      expect(up.remote != null, true);
      expect(seen.isNotEmpty, true);
      expect((seen.last - 1).abs() < 0.001, true);
      for (final m in c.members) {
        expect((await c.filesOf(m).link(up)).ok, true);
      }
    });

    test('someone outside the chat gets no link', () async {
      if (!c.secured) return;
      final up = await put();
      expect((await c.filesOf(c.outsider).link(up)).ok, false);
    });

    test('a cancelled message leaves none of its files', () async {
      final id = ChatIds.next();
      final first = await put(messageId: id), second = await put(messageId: id, n: 1);
      expect((await c.filesOf(c.members[0]).cancel(c.threadId, id)).ok, true);
      expect((await c.filesOf(c.members[0]).link(first)).failure, ChatFailure.notFound);
      expect((await c.filesOf(c.members[0]).link(second)).failure, ChatFailure.notFound);
    });

    test('a forward copies a file up already, for the other chat\'s members', () async {
      final up = await put();
      final copy = await c.filesOf(c.members[0]).copy(up, threadId: c.threadId, messageId: ChatIds.next(), n: 0, sender: c.members[0], members: c.members);
      expect(copy.ok, true, reason: 'copy failed: ${copy.failure}');
      expect(copy.value!.remote != up.remote, true);
      expect((await c.filesOf(c.members[1]).link(copy.value!)).ok, true);
    });

    test('wipe leaves none of the chat\'s files', () async {
      final up = await put();
      expect((await c.filesOf(c.members[0]).wipe(c.threadId)).ok, true);
      expect((await c.filesOf(c.members[0]).link(up)).failure, ChatFailure.notFound);
    });
  });
}
