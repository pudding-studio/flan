import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi_web/setup.dart';

// Update this checksum together with the plugin's SQLite WASM release (2.4.6).
const _expectedHash =
    '3981a48433ab7b554e5b602b960a18bbbae6ab8d2bf5d906646ca5beeea197d6';

Future<bool> _matchesRelease(List<int> bytes) async {
  final hash = await Sha256().hash(bytes);
  return hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join() ==
      _expectedHash;
}

Future<void> main() async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:sqflite_common_ffi_web/sqflite_ffi_web.dart'),
  );
  if (library == null || !Directory('web').existsSync()) {
    throw StateError('Run flutter pub get in the Flutter project root first.');
  }

  // Compile with the app's package graph. The plugin's setup command resolves
  // a separate webdev project that can be incompatible with the current SDK.
  final temp = await Directory('.dart_tool').createTemp('web_db_');
  try {
    final worker = File.fromUri(library.resolve('../web/sqflite_sw.dart'));
    final js = File.fromUri(temp.uri.resolve('sqflite_sw.js'));
    final result = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'js',
      '--packages=.dart_tool/package_config.json',
      '--no-source-maps',
      '-O2',
      worker.path,
      '-o',
      js.path,
    ]);
    if (result.exitCode != 0) {
      throw StateError('${result.stdout}\n${result.stderr}');
    }

    final wasm = File('web/sqlite3.wasm');
    if (!await wasm.exists() ||
        !await _matchesRelease(await wasm.readAsBytes())) {
      final uri = SqfliteWebSetupOptions().sqlite3WasmUri;
      final bytes = await http
          .readBytes(uri)
          .timeout(const Duration(minutes: 2));
      if (!await _matchesRelease(bytes)) {
        throw StateError('Unexpected SQLite WASM checksum for $uri.');
      }
      await wasm.writeAsBytes(bytes, flush: true);
    }
    await js.copy('web/sqflite_sw.js');
    stdout.writeln('Prepared web/sqflite_sw.js and web/sqlite3.wasm');
  } finally {
    await temp.delete(recursive: true);
  }
}
