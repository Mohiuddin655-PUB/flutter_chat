import '../delegates/chat_reports.dart';
import '../models/chat_report.dart';
import '../models/chat_result.dart';

/// Reports kept in memory only ([sent]): the default [ChatReports].
class MemoryReports implements ChatReports {
  /// Every report sent, oldest first.
  final sent = <({String uid, ChatReportBase report})>[];

  @override
  Future<ChatResult<void>> send(String uid, ChatReportBase report) async {
    sent.add((uid: uid, report: report));
    return const ChatOk(null);
  }
}
