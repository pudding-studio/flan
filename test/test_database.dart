import 'dart:io';

import 'package:flan/database/database_helper.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Each test owns a fresh database, including any WAL and journal files.
void useTestDatabase() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('flan-test-');
    await databaseFactory.setDatabasesPath(dir.path);
    addTearDown(() async {
      GenerationTasks.instance.clear();
      await DatabaseHelper.instance.closeDatabase();
      await dir.delete(recursive: true);
    });
  });
}
