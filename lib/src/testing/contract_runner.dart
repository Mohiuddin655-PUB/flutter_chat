import 'dart:async';

/// The test runner an app's tests hand the contracts (flutter_test's or package:test's own functions), so
/// flutter_chat itself depends on neither. The contracts check plain values only: `expect(actual, expected)`.
///
/// ```dart
/// const runner = ContractRunner(group: group, test: test, setUp: setUp, expect: expect);
/// ```
class ContractRunner {
  /// A runner made of the test library's own functions.
  const ContractRunner({required this.group, required this.test, required this.setUp, required this.expect});

  /// Groups a contract's cases under one name.
  final void Function(String description, void Function() body) group;

  /// Runs one case.
  final void Function(String description, FutureOr<void> Function() body) test;

  /// Runs before each case, to give it a fresh delegate.
  final void Function(FutureOr<void> Function() body) setUp;

  /// Fails the case when [actual] isn't [expected].
  final void Function(Object? actual, Object? expected, {String? reason}) expect;
}
