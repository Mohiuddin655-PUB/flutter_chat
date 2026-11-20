import 'package:flutter_chat/flutter_chat.dart';
import 'package:flutter_chat/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const runner = ContractRunner(group: group, test: test, setUp: setUp, expect: expect);

void main() => testChatRemote('MemoryRemote', () {
  final remote = MemoryRemote();
  return ChatContract(users: const ['7001', '7002', '7003'], remoteOf: (_) => remote);
}, runner: runner, settle: const Duration(milliseconds: 20));
