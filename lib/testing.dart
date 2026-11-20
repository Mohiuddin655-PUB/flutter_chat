/// The contracts' reference tests: an app runs them against its own delegates (its server, its files, its phone
/// database) to prove they keep what flutter_chat expects. Import only in tests.
library;

export 'src/testing/contract_runner.dart';
export 'src/testing/files_contract.dart';
export 'src/testing/local_contract.dart';
export 'src/testing/remote_contract.dart';
