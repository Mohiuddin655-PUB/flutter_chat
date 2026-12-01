import 'defaults/memory_blocks.dart';
import 'defaults/memory_files.dart';
import 'defaults/memory_local.dart';
import 'defaults/memory_remote.dart';
import 'defaults/memory_reports.dart';
import 'defaults/silent_notifier.dart';
import 'delegates/chat_blocks.dart';
import 'delegates/chat_cipher.dart';
import 'delegates/chat_extension.dart';
import 'delegates/chat_files.dart';
import 'delegates/chat_local.dart';
import 'delegates/chat_middleware.dart';
import 'delegates/chat_notifier.dart';
import 'delegates/chat_people.dart';
import 'delegates/chat_remote.dart';
import 'delegates/chat_reports.dart';
import 'delegates/chat_screens.dart';
import 'delegates/chat_user.dart';
import 'limits.dart';
import 'models/send_mode.dart';

/// Everything the package works with, given once to [Messaging.init]; a delegate not given is the in-memory default.
class MessagingConfig {
  /// Every delegate the package uses; each one left out is the in-memory default.
  MessagingConfig({
    ChatRemote? remote,
    ChatFiles? files,
    ChatLocal? local,
    ChatNotifier? notifier,
    ChatBlocks? blocks,
    ChatReports? reports,
    this.middleware = const [],
    this.extensions = const [],
    this.limits = const ChatLimits(),
    this.runner = 'app',
    this.receipts = true,
    this.sendMode = SendMode.app,
    this.sendFallback = true,
    this.cipher,
    this.user,
    this.people,
    this.screens,
  }) : remote = remote ?? MemoryRemote(),
       files = files ?? MemoryFiles(),
       local = local ?? MemoryLocal(),
       notifier = notifier ?? const SilentNotifier(),
       blocks = blocks ?? MemoryBlocks(),
       reports = reports ?? MemoryReports();

  /// The server (an adapter: Firebase, a socket server, the app's own).
  final ChatRemote remote;

  /// Where messages' files go.
  final ChatFiles files;

  /// What this phone keeps.
  final ChatLocal local;

  /// Tells the user about messages and uploads, and schedules the background job.
  final ChatNotifier notifier;

  /// Who blocked whom.
  final ChatBlocks blocks;

  /// Where reports go.
  final ChatReports reports;

  /// Steps every message and event passes, in this order.
  final List<ChatMiddleware> middleware;

  /// Chats that aren't on [remote] (an AI character's, a live chat's).
  final List<ChatExtension> extensions;

  /// How long, how many and how often.
  final ChatLimits limits;

  /// Who is signed in: given, the package logs them in and out itself (else the app calls login and logout).
  final ChatUser? user;

  /// Who people are, asked only for a push's sender; none: pushes carry no person.
  final ChatPeople? people;

  /// How the app shows and hides a chat's page, for [Messaging.open] and [Messaging.close]; none: they do nothing.
  final ChatScreens? screens;

  /// A chat marks what the user read when it is on top, tells what came, and listens to its receipts; false: the app
  /// does it itself (receipt_kit), and a chat does none of it.
  final bool receipts;

  /// End-to-end encryption, when the app gives one.
  final ChatCipher? cipher;

  /// Who sends here ("app", or a background job's own name): only one runner sends an account's outbox at a time.
  final String runner;

  /// How messages are sent, handed to [ChatRemote.send]; a remote may let its server's own switch win over it.
  final SendMode sendMode;

  /// A server send that can't reach the server tries an app send instead, where the remote can make one.
  final bool sendFallback;

  /// The server for [threadId]: an extension that owns it, else [remote].
  ChatRemote remoteOf(String threadId) {
    for (final e in extensions) {
      if (e.owns(threadId)) return e.remote;
    }
    return remote;
  }
}
