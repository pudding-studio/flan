import 'package:flan/database/database_helper.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/widgets/common/common_dropdown_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  testWidgets('the room dropdown notifies the app when None is selected', (
    tester,
  ) async {
    int? value = 42;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommonDropdownButton<int?>(
            value: value,
            items: const [42, null],
            onChanged: (id) => value = id,
            labelBuilder: (id) => id?.toString() ?? '없음',
            hintText: '없음',
          ),
        ),
      ),
    );
    await tester.tap(find.text('42').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('없음').last);
    await tester.pumpAndSettle();
    expect(value, isNull);
  });

  test(
    'copying without optional fields keeps them, explicit null clears all selections',
    () async {
      final id = await helper.createChatRoom(
        ChatRoom(
          characterId: 10,
          name: '원본',
          selectedChatPromptId: 12,
          selectedPersonaId: 7,
          selectedStartScenarioId: 8,
          selectedConditionPresetId: 9,
        ),
      );
      final before = (await helper.readChatRoom(id))!;
      final renamed = before.copyWith(name: '다음');
      expect(renamed.selectedChatPromptId, 12);
      expect(renamed.selectedPersonaId, 7);
      expect(renamed.selectedStartScenarioId, 8);
      await helper.updateChatRoom(
        renamed.copyWith(
          selectedChatPromptId: null,
          selectedPersonaId: null,
          selectedStartScenarioId: null,
          selectedConditionPresetId: null,
        ),
        previous: before,
      );
      final after = (await helper.readChatRoom(id))!;
      expect(after.selectedPersonaId, isNull);
      expect(after.selectedChatPromptId, isNull);
      expect(after.selectedStartScenarioId, isNull);
      expect(after.selectedConditionPresetId, isNull);
    },
  );

  test(
    'delayed memo and rename cannot overwrite a reply or model selection',
    () async {
      final chat = await seedChat(await helper.database, 'room');
      final before = (await helper.readChatRoom(chat.room))!;
      await helper.createChatMessage(
        ChatMessage(
          chatRoomId: chat.room,
          role: MessageRole.assistant,
          content: 'response',
          tokenCount: 43,
        ),
      );
      await helper.updateChatRoomTotalTokenCount(chat.room, markUpdated: true);
      await helper.updateChatRoom(
        before.copyWith(selectedModelId: 'new', showImages: true),
        previous: before,
      );
      await helper.updateChatRoom(
        before.copyWith(memo: 'updated memo'),
        previous: before,
      );
      await helper.updateChatRoom(
        before.copyWith(name: 'new name'),
        previous: before,
      );
      final after = (await helper.readChatRoom(chat.room))!;
      expect(after.name, 'new name');
      expect(after.memo, 'updated memo');
      expect(after.showImages, isTrue);
      expect(after.selectedModelId, 'new');
      expect(after.totalTokenCount, 76);
      expect(after.updatedAt.isBefore(before.updatedAt), isFalse);
      await helper.updateChatRoom(after.copyWith(totalTokenCount: 0));
      expect((await helper.readChatRoom(chat.room))!.totalTokenCount, 76);
    },
  );

  test(
    'rapid preset edits are serialized and a failed replacement rolls back',
    () async {
      final db = await helper.database;
      Future<void> replace(String value) =>
          helper.replacePromptConditionPresetValues(1, [
            PromptConditionPresetValue(conditionId: 1, value: value),
            PromptConditionPresetValue(conditionId: 2, value: value),
          ]);
      await Future.wait([replace('first'), replace('next'), replace('last')]);
      await db.execute(
        "CREATE TRIGGER reject_value BEFORE INSERT ON prompt_condition_preset_values WHEN NEW.condition_id = 2 BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(replace('failed'), throwsA(isA<DatabaseException>()));
      final values = await helper.readPromptConditionPresetValues(1);
      expect(values.map((v) => v.value), ['last', 'last']);
    },
  );
}
