import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/settings/backup_screen.dart';
import 'package:flan/services/backup/native_backup_service.dart';
import 'package:flan/widgets/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'test_database.dart';

class _BackupPicker extends FilePicker {
  _BackupPicker(this.file);

  final PlatformFile file;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([file]);
}

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial_completed': true,
      'app_locale': 'en',
    });
    PackageInfo.setMockInitialValues(
      appName: 'Flan',
      packageName: 'com.flanapp.flan',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final root = Directory(await getDatabasesPath());
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final id = await helper.createCharacter(Character(name: 'Archived'));
    final zip = File('${root.path}/archive.zip');
    await NativeBackupService(
      root,
    ).exportZip(await root.createTemp(), zip.path);
    FilePicker.platform = _BackupPicker(
      PlatformFile(
        name: 'archive.zip',
        path: zip.path,
        size: await zip.length(),
      ),
    );
    await helper.updateCharacter(Character(id: id, name: 'Current'));
    await (await SharedPreferences.getInstance()).setString('app_locale', 'ko');
  });

  testWidgets('a successful restore reloads the visible list and locale', (
    tester,
  ) async {
    Future<void> waitFor(String text) async {
      for (var i = 0; i < 250 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(find.text(text), findsOneWidget);
    }

    await tester.pumpWidget(
      AppStartup(initialize: () async {}, child: const MyApp()),
    );
    await waitFor('Current');
    await tester.pumpAndSettle();
    final home = tester.element(find.byType(CharacterScreen));
    Navigator.of(
      home,
    ).push(MaterialPageRoute<void>(builder: (_) => const BackupScreen()));
    await tester.pumpAndSettle();
    final button = find.text('백업 파일 선택');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BackupScreen), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    await waitFor('복구');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('취소'));
    await waitFor('백업 파일 선택');
    for (
      var i = 0;
      i < 150 && find.byIcon(Icons.arrow_back).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(home.mounted, isTrue);
    expect(
      (await tester.runAsync(helper.readAllCharacters))!.single.name,
      'Current',
    );
    await tester.tap(button);
    await waitFor('복구');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('복구'));
    await waitFor('복구 완료');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('확인'));
    await waitFor('Archived');
    await tester.pumpAndSettle();
    expect(home.mounted, isFalse);
    expect(find.text('Current'), findsNothing);
    expect(find.byType(BackupScreen), findsNothing);
    final restored = tester.element(find.byType(CharacterScreen));
    expect(Localizations.localeOf(restored), const Locale('en'));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
