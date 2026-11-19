import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_chat/testing.dart';

void main() {
  testChatFiles('MemoryFiles', () {
    final files = MemoryFiles();
    return FilesContract(
      threadId: ChatIds.next(),
      members: const ['7001', '7002'],
      outsider: '7003',
      filesOf: (_) => files,
      sample: () => const ChatFile(local: '/tmp/sample.jpg', size: 3, type: 'image/jpeg'),
      // Memory has no rules: anyone may read.
      secured: false,
    );
  });
  testChatLocal('MemoryLocal', MemoryLocal.new);
}
