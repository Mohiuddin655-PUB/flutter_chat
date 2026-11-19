import '../models/chat_report.dart';
import '../models/chat_result.dart';

/// Where reports go (an app's own reports, or the default's).
abstract interface class ChatReports {
  /// [report] sent by [uid].
  Future<ChatResult<void>> send(String uid, ChatReportBase report);
}
