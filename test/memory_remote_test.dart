import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_chat_testing/flutter_chat_testing.dart';

void main() => testChatRemote('MemoryRemote', () {
  final remote = MemoryRemote();
  return ChatContract(users: const ['7001', '7002', '7003'], remoteOf: (_) => remote);
}, settle: const Duration(milliseconds: 20));
