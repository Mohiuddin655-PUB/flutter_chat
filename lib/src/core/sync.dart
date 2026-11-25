import '../models/chat_page.dart';
import '../models/chat_result.dart';
import '../models/message.dart';
import 'fold.dart';
import 'guard.dart';
import 'session.dart';

/// [threadId]'s messages after what this phone has, up to [upTo], kept on the phone (through the middleware), without
/// opening the chat: what a push needs. Gives the messages fetched.
Future<List<Message>> pull(ChatSession s, String threadId, {required int upTo}) async {
  final local = s.config.local, remote = s.config.remoteOf(threadId);
  var synced = await kept(s.config, 'push synced', () => local.synced(s.uid, threadId), 0);
  // Nothing kept (a new phone): only the newest page; the chat reads older ones when scrolled to.
  if (synced == 0 && upTo > s.config.limits.page) synced = upTo - s.config.limits.page;
  final fetched = <Message>[];
  while (synced < upTo) {
    final page = await guard<ChatPage<Message>>(s.config, 'push pull', () => remote.since(threadId, synced, limit: s.config.limits.page));
    if (page is! ChatOk<ChatPage<Message>> || page.value.items.isEmpty) break;
    final fresh = [for (final m in page.value.items) ?await s.receive(m)];
    final last = page.value.items.map((m) => m.seq).reduce((a, b) => a > b ? a : b);
    await quietly(s.config, 'push keep', () async {
      final events = fresh.any((m) => m.content.silent);
      await local.saveMessages(s.uid, threadId, events ? settled(fresh, await local.messages(s.uid, threadId, limit: s.config.limits.page)) : fresh);
      await local.saveSynced(s.uid, threadId, last);
    });
    fetched.addAll(fresh);
    synced = last;
    if (page.value.last) break;
  }
  return fetched;
}
