import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/screens/settings/backup_screen.dart';
import 'package:flan/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('backup file selection is platform-specific and case-insensitive', () {
    expect(acceptsBackupFile('data.ZiP', web: false), isTrue);
    expect(acceptsBackupFile('새 파일.DB', web: false), isTrue);
    expect(acceptsBackupFile('data.JSON', web: true), isTrue);
    expect(acceptsBackupFile('data.json', web: false), isFalse);
    expect(acceptsBackupFile('data.zip', web: true), isFalse);
    expect(acceptsBackupFile('data.zip.txt', web: false), isFalse);
  });

  for (final language in ['ko', 'ja', 'en']) {
    testWidgets(
      '$language backup UI describes the actual format and API key handling',
      (tester) async {
        tester.view.physicalSize = const Size(360, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(
              seedColor: AppTheme.seedColor,
              brightness: Brightness.dark,
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(language),
            home: const BackupScreen(),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(BackupScreen)),
        );
        final description =
            kIsWeb ? l10n.backupWebSectionDesc : l10n.backupSectionDesc;
        final title = tester.element(find.text(l10n.backupTitle));
        if (kIsWeb) {
          final style = DefaultTextStyle.of(title).style;
          expect(style.fontFamily, 'NotoSansKR');
          expect(style.fontFamilyFallback, contains('NotoSansJPKanji'));
        }
        expect(description, contains('API'));
        expect(description, contains(kIsWeb ? 'JSON' : 'ZIP'));
        expect(find.text(description), findsOneWidget);
        expect(
          find.text(
            kIsWeb ? l10n.backupWebRestoreDesc : l10n.backupRestoreDesc,
          ),
          findsOneWidget,
        );
        expect(find.textContaining(kIsWeb ? '.zip' : '.json'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
