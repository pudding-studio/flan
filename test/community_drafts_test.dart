import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/screens/community/widgets/write_post_sheet.dart';
import 'package:flan/screens/community/widgets/write_comment_sheet.dart';

void main() {
  for (final comment in [false, true]) {
    testWidgets(
      'keyboard hides while drafting a ${comment ? "comment" : "post"}',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ko'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed:
                          () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder:
                                (_) =>
                                    comment
                                        ? const WriteCommentSheet(
                                          postTitle: '게시글',
                                          initialAuthor: '',
                                        )
                                        : const WritePostSheet(
                                          initialAuthor: '',
                                        ),
                          ),
                      child: const Text('open'),
                    ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        final field = find.byType(TextField).last;
        await tester.enterText(field, '작성 중인 문장');
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '작성 중인 문장');
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '작성 중인 문장');
      },
    );
  }
}
