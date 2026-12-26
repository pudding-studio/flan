import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/screens/tutorial/tutorial_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PendingFile extends FilePicker {
  final result = Completer<FilePickerResult?>();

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
  }) => result.future;
}

void main() {
  var completed = 0;
  Future<SharedPreferences> open(
    WidgetTester tester, {
    double scale = 1.0,
  }) async {
    completed = 0;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ChatModelSettingsProvider(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: TutorialScreen(
            onComplete: () {
              completed++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cancelling the file chooser unlocks setup without saving a key',
    (tester) async {
      final picker = _PendingFile();
      FilePicker.platform = picker;
      final prefs = await open(tester);
      await tap(tester, '다음');
      await tap(tester, 'Gemini Enterprise');
      await tester.tap(find.text('서비스 계정 JSON 파일 가져오기'));
      await tester.pump();
      picker.result.complete(null);
      await tester.pumpAndSettle();
      await tap(tester, 'Google AI Studio');
      expect(find.byType(TextField), findsOneWidget);
      expect(prefs.getKeys().where((k) => k.startsWith('api_key')), isEmpty);
    },
  );

  testWidgets(
    'the provider cannot change during Vertex account import or after leaving the screen',
    (tester) async {
      final picker = _PendingFile();
      FilePicker.platform = picker;
      final prefs = await open(tester);
      await tap(tester, '다음');
      await tap(tester, 'Gemini Enterprise');
      await tester.tap(find.text('서비스 계정 JSON 파일 가져오기'));
      await tester.pump();
      expect(
        tester
            .widget<FilterChip>(
              find.widgetWithText(FilterChip, 'Google AI Studio'),
            )
            .onSelected,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '다음'))
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      picker.result.complete(
        FilePickerResult([
          PlatformFile(name: 'invalid.json', size: 2, bytes: utf8.encode('{}')),
        ]),
      );
      await tester.pumpAndSettle();
      expect(prefs.getKeys().where((k) => k.startsWith('api_key')), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a typed key is explicitly saved before advancing', (
    tester,
  ) async {
    final prefs = await open(tester);
    await tap(tester, '다음');
    await tester.enterText(find.byType(TextField), '  dummy-value  ');
    await tester.pumpAndSettle();
    expect(prefs.getString('api_key_google'), isNull);
    await tap(tester, '저장 후 다음');
    expect(find.text('모델 설정'), findsOneWidget);
    expect(prefs.getString('api_key_google'), 'dummy-value');
    expect(jsonDecode(prefs.getString('api_keys_google')!), ['dummy-value']);
    expect(prefs.getString('api_key_vertex_ai'), isNull);
  });

  testWidgets('short screens with large type can finish setup without a key', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 430);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = await open(tester, scale: 1.5);
    for (var i = 0; i < 3; i++) {
      expect(tester.takeException(), isNull);
      await tap(tester, '다음');
    }
    expect(tester.takeException(), isNull);
    await tap(tester, '시작하기');
    expect(completed, 1);
    expect(prefs.getBool('tutorial_completed'), isTrue);
    expect(prefs.getKeys().where((k) => k.startsWith('api_key')), isEmpty);
  });
}
