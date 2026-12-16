import 'package:drift/drift.dart';

/// Web builds exist only to preview the UI with fake data; the offline queue
/// is never used there, so opening it is an error rather than a silent no-op.
QueryExecutor openAppDatabase() => LazyDatabase(() async =>
    throw UnsupportedError('The offline queue is not available on the web.'));
