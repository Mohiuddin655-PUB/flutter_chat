/// Chat logic for any app and any server, behind [Messaging.i]: the inbox, chats, sending with an outbox, members,
/// blocks and reports. No screens: each app draws its own. Every server, phone and app service is a delegate
/// ([ChatRemote], [ChatFiles], [ChatLocal], [ChatNotifier], [ChatBlocks], [ChatReports], [ChatMiddleware],
/// [ChatExtension]), with an in-memory default for each; [ChatScreens] lets [Messaging.open] show the app's own chat page.
library;

export 'src/chat.dart';
export 'src/config.dart';
export 'src/defaults/memory_blocks.dart';
export 'src/defaults/memory_files.dart';
export 'src/defaults/memory_local.dart';
export 'src/defaults/memory_remote.dart';
export 'src/defaults/memory_reports.dart';
export 'src/defaults/silent_notifier.dart';
export 'src/delegates/chat_blocks.dart';
export 'src/delegates/chat_cipher.dart';
export 'src/delegates/chat_extension.dart';
export 'src/delegates/chat_files.dart';
export 'src/delegates/chat_local.dart';
export 'src/delegates/chat_middleware.dart';
export 'src/delegates/chat_notifier.dart';
export 'src/delegates/chat_people.dart';
export 'src/delegates/chat_remote.dart';
export 'src/delegates/chat_reports.dart';
export 'src/delegates/chat_screens.dart';
export 'src/delegates/chat_user.dart';
export 'src/ids.dart';
export 'src/inbox.dart';
export 'src/limits.dart';
export 'src/messaging.dart';
export 'src/models/chat_event.dart';
export 'src/models/chat_failure.dart';
export 'src/models/chat_file.dart';
export 'src/models/chat_live.dart';
export 'src/models/chat_member.dart';
export 'src/models/chat_page.dart';
export 'src/models/chat_person.dart';
export 'src/models/chat_push.dart';
export 'src/models/chat_report.dart';
export 'src/models/chat_start.dart';
export 'src/models/chat_result.dart';
export 'src/models/chat_thread.dart';
export 'src/models/inbox_entry.dart';
export 'src/models/inbox_marks.dart';
export 'src/models/message.dart';
export 'src/models/message_content.dart';
export 'src/models/outbox_item.dart';
export 'src/models/send_mode.dart';
export 'src/models/send_result.dart';
