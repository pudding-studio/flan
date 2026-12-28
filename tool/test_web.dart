import 'dart:io';

import 'package:path/path.dart' as p;

// Browser-friendly suites. Tests relying on native SQLite or dart:io run on
// the VM via the regular flutter test command.
const _suites = [
  'api_key_selection',
  'app_startup',
  'auxiliary_messages',
  'backup_screen',
  'branch_tree',
  'cbs/cbs_risu_conformance',
  'character_book_lore',
  'character_file',
  'chat_search',
  'community_parser',
  'context_pdf',
  'custom_provider_editor',
  'file_transfer',
  'generation_tasks',
  'metadata_parser',
  'model_routing',
  'prompt_log',
  'provider_retry',
  'reply_notification',
  'retired_models',
  'request_portability',
  'risu_actions',
  'risu_markup',
  'risu_preset_converter',
  'tutorial',
];

Future<void> main(List<String> args) async {
  // The Flutter web test server serves test/, without an app asset bundle.
  final fonts = await Directory('test').createTemp('flan_test_fonts_');
  try {
    await for (final file in Directory('assets/fonts/context_pdf').list()) {
      if (file is File && file.path.endsWith('.ttf')) {
        await file.copy(p.join(fonts.path, p.basename(file.path)));
      }
    }
    final process = await Process.start(
      Platform.isWindows ? 'flutter.bat' : 'flutter',
      [
        'test',
        '--no-pub',
        '--platform',
        'chrome',
        '--dart-define=FLAN_TEST_FONTS=${p.basename(fonts.path)}',
        ...args,
        for (final name in _suites) 'test/${name}_test.dart',
      ],
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await process.exitCode;
  } finally {
    await fonts.delete(recursive: true);
  }
}
