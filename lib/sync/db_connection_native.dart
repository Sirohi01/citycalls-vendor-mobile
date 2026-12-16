import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

/// The on-device offline queue database.
QueryExecutor openAppDatabase() {
  return LazyDatabase(() async {
    // Per sqlite3_flutter_libs docs — must run before any sqlite3 API use on
    // Android/iOS so the bundled native library is picked up.
    if (Platform.isAndroid || Platform.isIOS) {
      await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    }
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'citycalls_vendor.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
