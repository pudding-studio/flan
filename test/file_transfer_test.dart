import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/custom_model.dart';
import 'package:flan/models/chat/custom_provider.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/services/backup/backup_preferences.dart';
import 'package:flan/services/custom_model_transfer.dart';
import 'package:flan/utils/file_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const provider = CustomProvider(
    id: 'provider',
    name: '테스트',
    baseUrl: 'https://test:pass@example.invalid/v1?key=sample-secret',
    apiKey: 'sample-secret',
    apiFormat: ApiFormat.claude,
    retryCount: 2,
  );
  const model = CustomModel(
    id: 'model',
    displayName: '표시',
    modelId: 'example',
    providerId: 'provider',
    apiKey: 'model-secret',
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'export paths are safe on desktop and keep Korean names and extensions',
    () {
      expect(FileTransfer.safeName('테스트 이름.json'), '테스트 이름.json');
      expect(FileTransfer.safeName('../자료/표지.flan'), isNot(contains('/')));
      expect(FileTransfer.safeName(r'C:\..\파일.png'), isNot(contains(r'\')));
      expect(FileTransfer.safeName('con.png'), '_con.png');
      expect(FileTransfer.safeName('..'), 'Flan');
      final long = FileTransfer.safeName('${'👍' * 300}.charx');
      expect(utf8.encode(long).length, lessThan(200));
      expect(long, endsWith('.charx'));
    },
  );

  test('the picker reads in-memory files without a local path', () async {
    final file = PlatformFile(
      name: '파일.json',
      size: 2,
      bytes: utf8.encode('{}'),
    );
    expect(utf8.decode(await FileTransfer.readBytes(file)), '{}');
  });

  test(
    'shared model files and web settings do not expose provider credentials',
    () async {
      final bytes = CustomModelTransfer.encode([provider], [model]);
      final prefs = BackupPreferences.validate(<String, dynamic>{
        'custom_providers': jsonEncode([provider.toJson()]),
        'custom_models': jsonEncode([model.toJson()]),
      }, native: false);
      for (final text in [utf8.decode(bytes), jsonEncode(prefs)]) {
        for (final secret in [
          'sample-secret',
          'model-secret',
          'test:pass',
          'apiKey',
        ]) {
          expect(text, isNot(contains(secret)));
        }
      }
      final settings = ChatModelSettingsProvider();
      await settings.initialized;
      final result = await CustomModelTransfer.importBytes(bytes, settings);
      expect(result, (providers: 1, models: 1));
      expect(settings.customProviders.single.apiFormat, ApiFormat.claude);
      expect(settings.customProviders.single.retryCount, 2);
      expect(settings.customProviders.single.apiKey, isEmpty);
      expect(
        settings.customModels.single.providerId,
        settings.customProviders.single.id,
      );
      expect(settings.customModels.single.displayName, '표시');
    },
  );

  test(
    'legacy provider keys import and model IDs stay unique in large lists',
    () async {
      final settings = ChatModelSettingsProvider();
      final bytes = utf8.encode(
        jsonEncode([
          {
            ...provider.toJson(),
            'models': [
              for (var i = 0; i < 100; i++)
                {'displayName': '이름 $i', 'modelId': 'm$i'},
            ],
          },
        ]),
      );
      await CustomModelTransfer.importBytes(bytes, settings);
      expect(settings.customProviders.single.apiKey, provider.apiKey);
      expect(
        settings.customModels.map((model) => model.id).toSet(),
        hasLength(100),
      );
    },
  );

  test('a malformed last model leaves both stored lists unchanged', () async {
    final settings = ChatModelSettingsProvider();
    await settings.initialized;
    await settings.addCustomProvider(provider);
    await settings.addCustomModel(model);
    final prefs = await SharedPreferences.getInstance();
    final previousProviders = prefs.getString('custom_providers');
    final previousModels = prefs.getString('custom_models');
    final bytes = utf8.encode(
      jsonEncode([
        provider.toJson(),
        {
          ...provider.toJson(),
          'models': [model.toJson(), false],
        },
      ]),
    );
    await expectLater(
      CustomModelTransfer.importBytes(bytes, settings),
      throwsFormatException,
    );
    expect(prefs.getString('custom_providers'), previousProviders);
    expect(prefs.getString('custom_models'), previousModels);
  });
}
