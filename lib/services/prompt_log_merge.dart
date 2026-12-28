import '../models/chat/summary_prompt_item.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/prompt_item.dart';
import '../models/prompt/prompt_item_folder.dart';
import 'prompt_output_format.dart';

typedef PromptItemLists =
    ({List<PromptItemFolder> folders, List<PromptItem> standalone});

/// Preserve the user's live history blocks, including their ranges and
/// conditions. Only the format is moved out of its folder to the very end.
PromptItemLists? mergeMainPrompt({
  required PromptOutputFormat format,
  required List<PromptItemFolder> folders,
  required List<PromptItem> standalone,
  required List<PromptItem> messages,
  required bool english,
  required bool overwrite,
  required int Function() nextId,
  int? target,
  bool insertAfter = false,
}) {
  final kept = <PromptItem>[];
  final mixed = <Object>[];
  int order(Object entry) =>
      entry is PromptItem ? entry.order : (entry as PromptItemFolder).order;
  final entries = <Object>[...folders, ...standalone]
    ..sort((a, b) => order(a).compareTo(order(b)));
  AuxiliaryPromptMessage asMessage(PromptItem item) => AuxiliaryPromptMessage(
    role: AuxiliaryPromptRole.parse(item.role.name),
    contentNative: item.content,
    contentEnglish: item.contentEnglish ?? '',
    isOutputFormat: item.isOutputFormat,
  );
  PromptItem create(AuxiliaryPromptMessage message, {String? name}) =>
      PromptItem(
        id: nextId(),
        name: name,
        role: PromptRole.values.byName(message.role.name),
        content: message.contentNative,
        contentEnglish: message.contentEnglish,
        isOutputFormat: message.isOutputFormat,
      );
  PromptItem? retain(PromptItem item) {
    if (item.role == PromptRole.chat) return item;
    final parts = format.partition(asMessage(item), itemName: item.name);
    final saved = parts.format;
    if (saved != null) {
      final keep =
          parts.body == null
              ? item.copyWithNullableFolderId(
                folderId: null,
                isOutputFormat: true,
              )
              : create(saved, name: format.name);
      kept.add(keep);
    }
    final body = parts.body;
    if (overwrite || body == null) return null;
    return item.copyWith(
      content: body.contentNative,
      contentEnglish: body.contentEnglish,
    );
  }

  for (final entry in entries) {
    if (entry is PromptItemFolder) {
      final items = entry.items.map(retain).whereType<PromptItem>().toList();
      if (items.isNotEmpty || !overwrite) {
        mixed.add(entry.copyWith(items: items));
      }
    } else if (retain(entry as PromptItem) case final item?) {
      mixed.add(item);
    }
  }
  if (kept.isEmpty) kept.add(create(format.fallback, name: format.name));
  final imported = format.incoming(messages, kept.map(asMessage));
  if (imported.isEmpty) return null;
  final added = [for (final item in imported) item.copyWith(id: nextId())];
  bool place(List<Object> list, PromptItemFolder? folder) {
    final index = list.indexWhere((i) => i is PromptItem && i.id == target);
    if (index < 0) return false;
    if (!insertAfter) {
      final old = list.removeAt(index) as PromptItem;
      added[0] = old.copyWith(
        role: added.first.role,
        content: english ? old.content : added.first.content,
        contentEnglish:
            english ? added.first.contentEnglish : old.contentEnglish,
      );
    }
    list.insertAll(
      index + (insertAfter ? 1 : 0),
      added.map<PromptItem>(
        (m) => m.copyWithNullableFolderId(folderId: folder?.id),
      ),
    );
    return true;
  }

  final placed =
      !overwrite &&
      target != null &&
      (place(mixed, null) ||
          mixed.whereType<PromptItemFolder>().any((f) => place(f.items, f)));
  if (!placed) mixed.insertAll(overwrite ? 0 : mixed.length, added);
  mixed.addAll(kept);
  final groups = <PromptItemFolder>[], root = <PromptItem>[];
  for (final (i, entry) in mixed.indexed) {
    if (entry is PromptItemFolder) {
      groups.add(
        entry.copyWith(
          order: i,
          items: [
            for (final (j, m) in entry.items.indexed) m.copyWith(order: j),
          ],
        ),
      );
    } else {
      root.add((entry as PromptItem).copyWith(order: i));
    }
  }
  return (folders: groups, standalone: root);
}

/// The summary target occupies the same position as the dynamic chat block
/// in a main prompt, but its editor stores a single-language JSON list.
List<SummaryPromptItem>? mergeSummaryPrompt({
  required PromptOutputFormat format,
  required List<SummaryPromptItem> items,
  required List<PromptItem> messages,
  required bool overwrite,
  int? target,
  bool insertAfter = false,
}) {
  var next = -1;
  final result = mergeMainPrompt(
    format: format,
    folders: [],
    standalone: [
      for (final (i, item) in items.indexed)
        PromptItem(
          id: i,
          order: i,
          name: item.name,
          content: item.content,
          role:
              item.role == SummaryPromptRole.summary
                  ? PromptRole.chat
                  : PromptRole.values.byName(item.role.name),
          isOutputFormat: item.isOutputFormat,
          isExpanded: item.isExpanded,
        ),
    ],
    messages: messages,
    english: false,
    overwrite: overwrite,
    nextId: () => next--,
    target: target,
    insertAfter: insertAfter,
  );
  if (result == null) return null;
  return [
    for (final item in result.standalone)
      SummaryPromptItem(
        role:
            item.role == PromptRole.chat
                ? SummaryPromptRole.summary
                : SummaryPromptRole.values.byName(item.role.name),
        content: item.content,
        name: item.name,
        order: item.order,
        isExpanded: item.isExpanded,
        isOutputFormat: item.isOutputFormat,
      ),
  ];
}
