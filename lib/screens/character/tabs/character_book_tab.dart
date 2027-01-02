import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../constants/ui_constants.dart';
import '../../../models/character/character_book_folder.dart';
import '../../../utils/common_dialog.dart';
import '../../../utils/card_fields.dart';
import '../../../utils/file_transfer.dart';
import '../../../utils/lorebook_codec.dart';
import '../../../widgets/character/character_book_category_fields.dart';
import '../../../widgets/common/common_draggable_folder_list.dart';
import '../../../widgets/common/common_editable_expandable_item.dart';
import '../../../widgets/common/common_edit_text.dart';
import '../../../widgets/common/common_empty_state.dart';
import '../../../widgets/common/common_field_section.dart';
import '../../../widgets/common/common_segmented_button.dart';
import '../../../widgets/common/common_title_medium.dart';

/// 설정집 탭.
///
/// 상단 SelectChip으로 카테고리(등장인물·지역/장소·역사/사건·기타)를 필터링하고,
/// 각 카테고리별로 서로 다른 세부 필드를 편집할 수 있다. 폴더 구조는 '기타'
/// 카테고리에서만 활성화된다 — 등장인물·지역/장소·역사/사건은 플랫 리스트다.
class CharacterBookTab extends StatefulWidget {
  final List<CharacterBookFolder> folders;
  final List<CharacterBook> standaloneCharacterBooks;
  final String characterName;
  final VoidCallback onUpdate;

  const CharacterBookTab({
    super.key,
    required this.folders,
    required this.standaloneCharacterBooks,
    required this.characterName,
    required this.onUpdate,
  });

  @override
  State<CharacterBookTab> createState() => _CharacterBookTabState();
}

class _CharacterBookTabState extends State<CharacterBookTab> {
  final Map<String, TextEditingController> _fieldControllers = {};

  int _nextTempId = -1;
  int _getNextTempId() => _nextTempId--;

  /// 현재 필터/작성 중인 카테고리. 신규 항목은 이 값으로 생성된다.
  CharacterBookCategory _selectedCategory = CharacterBookCategory.character;

  @override
  void dispose() {
    for (var controller in _fieldControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _getFieldController(String key, String initialValue) {
    if (!_fieldControllers.containsKey(key)) {
      _fieldControllers[key] = TextEditingController(text: initialValue);
    }
    return _fieldControllers[key]!;
  }

  void _notifyUpdate({bool rebuildUI = true}) {
    widget.onUpdate();
    if (rebuildUI) {
      setState(() {});
    }
  }

  int _getNextMixedOrder() {
    int maxOrder = -1;
    for (final folder in widget.folders) {
      if (folder.order > maxOrder) maxOrder = folder.order;
    }
    for (final item in widget.standaloneCharacterBooks) {
      if (item.order > maxOrder) maxOrder = item.order;
    }
    return maxOrder + 1;
  }

  /// Flat standalone list filtered to the currently selected category.
  /// Non-other categories never use folders, so folder-contained items are
  /// excluded from non-other views.
  List<CharacterBook> _visibleStandalone() {
    return widget.standaloneCharacterBooks
        .where((b) => b.category == _selectedCategory)
        .toList();
  }

  /// Folders are only surfaced in the '기타' category view. Returns an empty
  /// list otherwise so the drag-drop widget hides the folder UI entirely.
  List<CharacterBookFolder> _visibleFolders() {
    if (_selectedCategory != CharacterBookCategory.other) return [];
    return widget.folders;
  }

  /// SillyTavern / RisuAI character_book JSON에서 가져오기
  Future<void> _importCharacterBooks() async {
    try {
      final file = await FileTransfer.pick(json: true);
      if (file == null || !mounted) return;
      final l10n = AppLocalizations.of(context);
      final json = asObject(jsonDecode(utf8.decode(file.bytes)));
      final entries = json['entries'] ?? json['data'];
      final invalid = <int>[];
      final books = LorebookCodec.read(entries, -1,
          invalid: invalid, risu: !json.containsKey('entries'));
      if (books.isEmpty) {
        CommonDialog.showSnackBar(
          context: context,
          message: entries is! Map && entries is! List
              ? l10n.characterBookInvalidFormat
              : l10n.characterBookNoImport,
        );
        return;
      }
      final first = _getNextMixedOrder();
      _selectedCategory = books.first.category;
      widget.standaloneCharacterBooks.addAll([
        for (var i = 0; i < books.length; i++)
          books[i].copyWith(id: _getNextTempId(), order: first + i),
      ]);
      _notifyUpdate();
      CommonDialog.showSnackBar(
        context: context,
        message: [
          l10n.compatLoreImported(books.length),
          if (invalid.isNotEmpty) l10n.compatSkippedEntries(invalid.join(', ')),
        ].join('\n'),
      );
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).characterBookImportFailed(e.toString()),
        );
      }
    }
  }

  Future<void> _exportCharacterBooks() async {
    try {
      final allBooks = <CharacterBook>[];
      for (final folder in widget.folders) {
        allBooks.addAll(folder.characterBooks);
      }
      allBooks.addAll(widget.standaloneCharacterBooks);

      if (allBooks.isEmpty) {
        if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: AppLocalizations.of(context).characterBookNoExport,
          );
        }
        return;
      }

      final json = const JsonEncoder.withIndent('  ').convert({
        'entries': LorebookCodec.worldInfo(allBooks),
      });
      final target = await FileTransfer.save('character_book.json', utf8.encode(json));
      if (mounted && target != null) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).characterExportSuccessIos(target),
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).characterBookExportFailed(e.toString()),
        );
      }
    }
  }

  void _addFolder() {
    final newFolderName = AppLocalizations.of(context).characterBookNewFolder;
    setState(() {
      final newFolder = CharacterBookFolder(
        id: _getNextTempId(),
        characterId: -1,
        name: newFolderName,
        order: _getNextMixedOrder(),
      );
      widget.folders.add(newFolder);
    });
    _notifyUpdate();
  }

  void _addCharacterBook(CharacterBookFolder? folder) {
    final newName = AppLocalizations.of(context).characterBookNewItem;
    setState(() {
      final newCharacterBook = CharacterBook(
        id: _getNextTempId(),
        characterId: -1,
        folderId: folder?.id,
        name: newName,
        order: folder != null ? folder.characterBooks.length : _getNextMixedOrder(),
        isExpanded: true,
        category: _selectedCategory,
      );

      if (folder != null) {
        folder.characterBooks.add(newCharacterBook);
      } else {
        widget.standaloneCharacterBooks.add(newCharacterBook);
      }
    });
    _notifyUpdate();
  }

  Future<void> _deleteFolder(CharacterBookFolder folder) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.characterBookFolderDeleteTitle,
      content: folder.name,
      confirmText: l10n.commonDelete,
      isDestructive: true,
    );

    if (confirmed == true) {
      setState(() {
        widget.folders.remove(folder);
      });
      _notifyUpdate();
    }
  }

  Future<void> _deleteCharacterBook(CharacterBook characterBook, CharacterBookFolder? folder) async {
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: characterBook.name,
    );

    if (confirmed) {
      setState(() {
        if (folder != null) {
          folder.characterBooks.remove(characterBook);
        } else {
          widget.standaloneCharacterBooks.remove(characterBook);
        }
      });
      _notifyUpdate();
    }
  }

  void _moveCharacterBookToFolder(CharacterBook characterBook, CharacterBookFolder? fromFolder, CharacterBookFolder toFolder) {
    setState(() {
      if (fromFolder != null) {
        fromFolder.characterBooks.remove(characterBook);
      } else {
        widget.standaloneCharacterBooks.remove(characterBook);
      }
      toFolder.characterBooks.add(characterBook);
      characterBook.order = toFolder.characterBooks.length - 1;
    });
    _notifyUpdate();
  }

  void _moveCharacterBookOutOfFolder(CharacterBook characterBook, CharacterBookFolder fromFolder) {
    setState(() {
      fromFolder.characterBooks.remove(characterBook);
      characterBook.order = _getNextMixedOrder();
      widget.standaloneCharacterBooks.add(characterBook);
    });
    _notifyUpdate();
  }

  void _reorderCharacterBook(CharacterBook draggedCharacterBook, int targetIndex, CharacterBookFolder? folder) {
    setState(() {
      if (folder != null) {
        final characterBooks = folder.characterBooks;
        final draggedIndex = characterBooks.indexOf(draggedCharacterBook);
        if (draggedIndex == -1) return;
        characterBooks.removeAt(draggedIndex);
        final insertIndex = targetIndex > draggedIndex ? targetIndex - 1 : targetIndex;
        characterBooks.insert(insertIndex.clamp(0, characterBooks.length), draggedCharacterBook);
        for (var i = 0; i < characterBooks.length; i++) {
          characterBooks[i].order = i;
        }
      } else {
        _reassignMixedOrder(movedItem: draggedCharacterBook, targetMixedIndex: targetIndex);
      }
    });
    _notifyUpdate();
  }

  void _reorderFolder(CharacterBookFolder folder, int targetMixedIndex) {
    setState(() {
      _reassignMixedOrder(movedFolder: folder, targetMixedIndex: targetMixedIndex);
    });
    _notifyUpdate();
  }

  void _reassignMixedOrder({CharacterBook? movedItem, CharacterBookFolder? movedFolder, required int targetMixedIndex}) {
    final entries = <Object>[...widget.folders, ...widget.standaloneCharacterBooks];
    entries.sort((a, b) {
      final orderA = a is CharacterBookFolder ? a.order : (a as CharacterBook).order;
      final orderB = b is CharacterBookFolder ? b.order : (b as CharacterBook).order;
      return orderA.compareTo(orderB);
    });

    final moved = movedItem ?? movedFolder!;
    final fromIndex = entries.indexOf(moved);
    if (fromIndex != -1) {
      entries.removeAt(fromIndex);
      final insertIndex = fromIndex < targetMixedIndex ? targetMixedIndex - 1 : targetMixedIndex;
      entries.insert(insertIndex.clamp(0, entries.length), moved);
    }

    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry is CharacterBookFolder) {
        entry.order = i;
      } else if (entry is CharacterBook) {
        entry.order = i;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(UIConstants.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: CommonTitleMedium(
              text: l10n.characterBookSection,
              helpMessage: l10n.characterBookSectionHelp,
            ),
          ),
          const SizedBox(height: 8),
          _buildCategoryChips(),
          const SizedBox(height: 8),
          Expanded(
            child: CommonDraggableFolderList<CharacterBookFolder, CharacterBook>(
              // ValueKey tied to category forces the drag/drop widget to fully
              // rebuild when the user switches categories — without this it
              // holds onto stale order/index state from the previous filter.
              key: ValueKey('characterBookList_${_selectedCategory.name}'),
              folders: _visibleFolders(),
              standaloneItems: _visibleStandalone(),
              getFolderId: (folder) => folder.id,
              getFolderName: (folder) => folder.name,
              getFolderExpanded: (folder) => folder.isExpanded,
              getFolderItems: (folder) => folder.characterBooks,
              getFolderOrder: (folder) => folder.order,
              getItemId: (item) => item.id,
              getItemOrder: (item) => item.order,
              itemContentBuilder: _buildCharacterBookCard,
              getItemIcon: (item) => characterBookCategoryIcon(item.category),
              getItemName: (item) => item.name,
              onReorderItem: _reorderCharacterBook,
              onMoveItemToFolder: _moveCharacterBookToFolder,
              onMoveItemOutOfFolder: _moveCharacterBookOutOfFolder,
              onReorderFolder: _reorderFolder,
              onFolderNameChanged: (folder, newName) {
                folder.name = newName;
                _notifyUpdate();
              },
              onFolderExpandedChanged: (folder, isExpanded) {
                setState(() {
                  folder.isExpanded = isExpanded;
                });
              },
              onDeleteFolder: _deleteFolder,
              onAddItem: _addCharacterBook,
              onAddFolder: _addFolder,
              extraActions: [
                _buildSquareIconButton(
                  icon: Icons.download_outlined,
                  onPressed: _importCharacterBooks,
                ),
                _buildSquareIconButton(
                  icon: Icons.upload_outlined,
                  onPressed: _exportCharacterBooks,
                ),
              ],
              itemTypeKey: 'characterBook',
              addItemLabel: l10n.characterBookAddItem,
              // Folders only apply to the '기타' category; hide the add-folder
              // button label for other categories so the UI doesn't advertise
              // an option that wouldn't persist in context.
              addFolderLabel: _selectedCategory == CharacterBookCategory.other
                  ? l10n.characterBookAddFolder
                  : null,
              emptyWidget: CommonEmptyState(
                message: l10n.characterBookEmpty,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Row(
        children: [
          for (final category in CharacterBookCategory.values) ...[
            ChoiceChip(
              label: Text(category.displayName),
              selected: _selectedCategory == category,
              onSelected: (selected) {
                if (!selected) return;
                setState(() {
                  _selectedCategory = category;
                });
              },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildSquareIconButton({
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 48,
      width: 48,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Icon(icon, size: 20),
      ),
    );
  }

  Widget _buildCharacterBookCard(BuildContext context, CharacterBook book, CharacterBookFolder? folder) {
    return CommonEditableExpandableItem(
      key: ValueKey(book.id),
      icon: Icon(
        characterBookCategoryIcon(book.category),
        size: UIConstants.iconSizeMedium,
        color: Theme.of(context).colorScheme.secondary,
      ),
      name: book.name,
      isExpanded: book.isExpanded,
      onToggleExpanded: () {
        if (book.isExpanded) {
          FocusScope.of(context).unfocus();
        }
        setState(() {
          book.isExpanded = !book.isExpanded;
        });
      },
      onDelete: () => _deleteCharacterBook(book, folder),
      nameHint: AppLocalizations.of(context).characterBookNameHint,
      onNameChanged: (value) {
        book.name = value;
        _notifyUpdate();
      },
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (book.category == CharacterBookCategory.character)
            _buildSubNamesField(book),
          _buildActivationConditionField(book),
          if (book.enabled == CharacterBookActivationCondition.keyBased) ...[
            _buildActivationKeysField(book),
            _buildSecondaryKeyUsageField(book),
            if (book.secondaryKeyUsage == CharacterBookSecondaryKeyUsage.enabled)
              _buildSecondaryKeysField(book),
          ],
          // 배치순서는 '기타' 카테고리에서만 사용
          if (book.category == CharacterBookCategory.other)
            _buildDeploymentOrderField(book),
          _buildAutoSummaryInsertField(book),
          _buildOneLineDescriptionField(book),
          CharacterBookCategoryFields(
            book: book,
            controllerFor: (fieldKey, initialValue) => _getFieldController(
                'characterBook_${book.id}_$fieldKey', initialValue),
            onChanged: _notifyUpdate,
            characterName: widget.characterName,
          ),
        ],
      ),
    );
  }

  Widget _buildSubNamesField(CharacterBook book) {
    final l10n = AppLocalizations.of(context);
    final key = 'characterBook_${book.id}_subNames';
    final controller = _getFieldController(key, book.subNames);

    return CommonFieldSection(
      label: l10n.characterBookFieldSubNames,
      child: CommonEditText(
        controller: controller,
        hintText: l10n.characterBookFieldSubNamesHint,
        size: CommonEditTextSize.small,
        onFocusLost: (value) {
          book.subNames = value;
          _notifyUpdate(rebuildUI: false);
        },
      ),
    );
  }

  Widget _buildActivationConditionField(CharacterBook book) {
    return CommonFieldSection(
      label: AppLocalizations.of(context).characterBookActivationCondition,
      child: CommonSegmentedButton<CharacterBookActivationCondition>(
        values: CharacterBookActivationCondition.values,
        selected: book.enabled,
        onSelectionChanged: (selected) {
          setState(() {
            book.enabled = selected;
          });
          _notifyUpdate();
        },
        labelBuilder: (condition) => condition.displayName,
      ),
    );
  }

  Widget _buildActivationKeysField(CharacterBook book) {
    final l10n = AppLocalizations.of(context);
    final key = 'characterBook_${book.id}_keys';
    final controller = _getFieldController(key, book.keys.join(', '));

    return CommonFieldSection(
      label: l10n.characterBookActivationKey,
      child: CommonEditText(
        controller: controller,
        hintText: l10n.characterBookKeysHint,
        size: CommonEditTextSize.small,
        onFocusLost: (value) {
          book.keys = value
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          _notifyUpdate(rebuildUI: false);
        },
      ),
    );
  }

  Widget _buildSecondaryKeyUsageField(CharacterBook book) {
    return CommonFieldSection(
      label: AppLocalizations.of(context).characterBookSecondaryKey,
      child: CommonSegmentedButton<CharacterBookSecondaryKeyUsage>(
        values: CharacterBookSecondaryKeyUsage.values,
        selected: book.secondaryKeyUsage,
        onSelectionChanged: (selected) {
          setState(() {
            book.secondaryKeyUsage = selected;
          });
          _notifyUpdate();
        },
        labelBuilder: (usage) => usage.displayName,
      ),
    );
  }

  Widget _buildSecondaryKeysField(CharacterBook book) {
    final l10n = AppLocalizations.of(context);
    final key = 'characterBook_${book.id}_secondaryKeys';
    final controller = _getFieldController(key, book.secondaryKeys.join(', '));

    return CommonFieldSection(
      label: l10n.characterBookSecondaryKey,
      child: CommonEditText(
        controller: controller,
        hintText: l10n.characterBookKeysHint,
        size: CommonEditTextSize.small,
        onFocusLost: (value) {
          book.secondaryKeys = value
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          _notifyUpdate(rebuildUI: false);
        },
      ),
    );
  }

  Widget _buildDeploymentOrderField(CharacterBook book) {
    final key = 'characterBook_${book.id}_insertionOrder';
    final controller = _getFieldController(key, book.insertionOrder.toString());

    return CommonFieldSection(
      label: AppLocalizations.of(context).characterBookInsertionOrder,
      child: CommonEditText(
        controller: controller,
        hintText: '0',
        size: CommonEditTextSize.small,
        keyboardType: TextInputType.number,
        onFocusLost: (value) {
          final intValue = int.tryParse(value);
          if (intValue != null) {
            book.insertionOrder = intValue;
            _notifyUpdate(rebuildUI: false);
          }
        },
      ),
    );
  }

  Widget _buildAutoSummaryInsertField(CharacterBook book) {
    final l10n = AppLocalizations.of(context);
    return CommonFieldSection(
      label: l10n.characterBookAutoSummaryInsert,
      child: CommonSegmentedButton<bool>(
        values: const [true, false],
        selected: book.autoSummaryInsert,
        onSelectionChanged: (selected) {
          setState(() {
            book.autoSummaryInsert = selected;
          });
          _notifyUpdate();
        },
        labelBuilder: (v) =>
            v ? l10n.characterBookAutoSummaryInsertOn : l10n.characterBookAutoSummaryInsertOff,
      ),
    );
  }

  Widget _buildOneLineDescriptionField(CharacterBook book) {
    final l10n = AppLocalizations.of(context);
    final key = 'characterBook_${book.id}_oneLineDescription';
    final controller = _getFieldController(key, book.oneLineDescription);

    return CommonFieldSection(
      label: l10n.characterBookOneLineDescription,
      child: CommonEditText(
        controller: controller,
        hintText: _oneLineHintForCategory(book.category, l10n),
        size: CommonEditTextSize.small,
        onFocusLost: (value) {
          book.oneLineDescription = value;
          _notifyUpdate(rebuildUI: false);
        },
      ),
    );
  }

  String _oneLineHintForCategory(CharacterBookCategory category, AppLocalizations l10n) {
    switch (category) {
      case CharacterBookCategory.character:
        return l10n.characterBookOneLineHintCharacter;
      case CharacterBookCategory.location:
        return l10n.characterBookOneLineHintLocation;
      case CharacterBookCategory.event:
        return l10n.characterBookOneLineHintEvent;
      case CharacterBookCategory.other:
        return l10n.characterBookOneLineHintOther;
    }
  }
}
