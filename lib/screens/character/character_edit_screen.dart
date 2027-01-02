import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/ui_constants.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/localization_provider.dart';
import '../../providers/tokenizer_provider.dart';
import '../../services/character_save_service.dart';
import '../../utils/token_counter.dart';
import '../../database/database_helper.dart';
import '../../models/character/character.dart';
import '../../models/character/cover_image.dart';
import '../../models/character/character_book_folder.dart';
import '../../models/character/persona.dart';
import '../../models/character/start_scenario.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/common/common_custom_text_field.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/common_edit_text.dart';
import '../../widgets/common/common_title_medium.dart';
import 'tabs/additional_image_tab.dart';
import '../../models/character/emotion_mode.dart';
import '../../widgets/character/emotion_settings_section.dart';
import 'tabs/background_image_tab.dart';
import 'tabs/cover_image_tab.dart';
import 'tabs/character_book_tab.dart';
import 'tabs/persona_tab.dart';
import 'tabs/start_scenario_tab.dart';

enum _DraftAction { discard, restore }

class CharacterEditScreen extends StatefulWidget {
  final int? characterId;

  const CharacterEditScreen({super.key, this.characterId});

  @override
  State<CharacterEditScreen> createState() => _CharacterEditScreenState();
}

class _CharacterEditScreenState extends State<CharacterEditScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _creatorNotesController = TextEditingController();
  final _keywordsController = TextEditingController();
  final _descriptionController = TextEditingController();

  // 로어북 관련 상태
  final List<CharacterBookFolder> _folders = [];
  final List<CharacterBook> _standaloneCharacterBooks = [];

  // 페르소나 관련 상태
  final List<Persona> _personas = [];

  // 시작설정 관련 상태
  final List<StartScenario> _startScenarios = [];

  // 표지 관련 상태
  final List<CoverImage> _coverImages = [];
  int? _selectedCoverImageId;

  // 추가 이미지 상태
  final List<CoverImage> _additionalImages = [];

  // 배경 이미지 상태
  final List<CoverImage> _backgroundImages = [];

  // 감정 이미지 상태
  final List<CoverImage> _emotionImages = [];
  EmotionMode _emotionMode = EmotionMode.none;
  String? _emotionInstructions;
  String? _sourceData;
  String? _risuDisplay;

  // 세계 날짜
  DateTime? _worldStartDate;

  // SNS 설정 컨트롤러
  final _communityNameController = TextEditingController();
  final _communityMoodController = TextEditingController();
  final _communityLanguageController = TextEditingController();

  // 데이터베이스
  final DatabaseHelper _db = DatabaseHelper.instance;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _choosingDraft = false;
  Timer? _draftTimer;
  late final Map<String, String> _originalFields;
  late SharedPreferences _prefs;

  bool get _isEditMode => widget.characterId != null;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 10, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());

    // 텍스트 컨트롤러에 리스너 추가하여 자동 저장
    _nameController.addListener(_autoSave);
    _nicknameController.addListener(_autoSave);
    _creatorNotesController.addListener(_autoSave);
    _keywordsController.addListener(_autoSave);
    _descriptionController.addListener(_autoSave);
    _communityNameController.addListener(_autoSave);
    _communityMoodController.addListener(_autoSave);
    _communityLanguageController.addListener(_autoSave);
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (_isEditMode) await _loadCharacterData();
      if (!mounted) return;
      _fillDefaultCommunityLanguageIfEmpty();
      _originalFields = _draftData().map(
        (key, value) => MapEntry(key, jsonEncode(value)),
      );
      await _checkAndRestoreAutoSave();
      _choosingDraft = false;
      if (!mounted) return;
      _fillDefaultCommunityLanguageIfEmpty();
      setState(() => _isLoading = false);
    } catch (error) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(
          context,
        ).characterEditDataLoadFailed(error.toString()),
      );
      // A partial snapshot is unsafe to save over an existing character.
      Navigator.maybePop(context);
    }
  }

  Future<void> _loadCharacterData() async {
    final id = widget.characterId!;
    final character = await _db.readCharacter(id);
    if (!mounted) return;
    if (character == null) throw StateError('Character no longer exists');
    _nameController.text = character.name;
    _nicknameController.text = character.nickname ?? '';
    _creatorNotesController.text = character.creatorNotes ?? '';
    _keywordsController.text = character.tags.join(', ');
    _descriptionController.text = character.description ?? '';
    _selectedCoverImageId = character.selectedCoverImageId;

    _communityNameController.text = character.communityName ?? '';
    _communityMoodController.text = character.communityMood ?? '';
    _communityLanguageController.text = character.communityLanguage ?? '';
    _worldStartDate = character.worldStartDate;
    _emotionMode = character.emotionMode;
    _emotionInstructions = character.emotionInstructions;
    _sourceData = character.sourceData;
    _risuDisplay = character.risuDisplay;

    final folders = await _db.readCharacterBookFolders(id);
    for (final folder in folders) {
      final books = await _db.readCharacterBooksByFolder(folder.id!);
      for (final book in books) {
        await _loadBookImages(book);
      }
      folder.characterBooks.addAll(books);
    }
    _folders.addAll(folders);
    final standalone = await _db.readStandaloneCharacterBooks(id);
    for (final book in standalone) {
      await _loadBookImages(book);
    }
    _standaloneCharacterBooks.addAll(standalone);
    _personas.addAll(await _db.readPersonas(id));
    _startScenarios.addAll(await _db.readStartScenarios(id));
    _coverImages.addAll(await _db.readCoverImages(id));
    _additionalImages.addAll(await _db.readAdditionalImages(id));
    _backgroundImages.addAll(await _db.readBackgroundImages(id));
    _emotionImages.addAll(await _db.readEmotionImages(id));
  }

  Future<void> _loadBookImages(CharacterBook book) async {
    if (book.id == null || book.id! <= 0) return;
    final images = await _db.readCharacterBookImages(book.id!);
    book.images
      ..clear()
      ..addAll(images);
  }

  @override
  void dispose() {
    if (_draftTimer?.isActive == true) {
      _draftTimer!.cancel();
      unawaited(_writeDraft());
    }
    _tabController.dispose();
    _nameController.dispose();
    _nicknameController.dispose();
    _creatorNotesController.dispose();
    _keywordsController.dispose();
    _descriptionController.dispose();
    _communityNameController.dispose();
    _communityMoodController.dispose();
    _communityLanguageController.dispose();
    super.dispose();
  }

  String _getAutoSaveKey() {
    // 편집 모드면 characterId 기반, 생성 모드면 'new' 키 사용
    return _isEditMode
        ? 'autosave_character_${widget.characterId}'
        : 'autosave_character_new';
  }

  void _fillDefaultCommunityLanguageIfEmpty() {
    if (_communityLanguageController.text.isNotEmpty) return;
    final defaultLanguage =
        context.read<LocalizationProvider>().effectiveAiLanguageName;
    _communityLanguageController.text = defaultLanguage;
  }

  // Compare metadata without re-encoding every image on each keystroke.
  Map<String, dynamic> _draftData({bool includeBytes = false}) {
    Map<String, dynamic> imageMap(CoverImage image) =>
        image.toMap()
          ..['image_data'] =
              includeBytes && image.imageData != null
                  ? base64Encode(image.imageData!)
                  : null;
    Map<String, dynamic> bookMap(CharacterBook book) =>
        book.toMap()..['images'] = book.images.map(imageMap).toList();
    return {
      'name': _nameController.text,
      'nickname': _nicknameController.text,
      'creatorNotes': _creatorNotesController.text,
      'keywords': _keywordsController.text,
      'description': _descriptionController.text,
      'selectedCoverImageId': _selectedCoverImageId,
      'folders':
          _folders.map((f) {
            final folderMap = f.toMap();
            folderMap['characterBooks'] =
                f.characterBooks.map(bookMap).toList();
            return folderMap;
          }).toList(),
      'standaloneCharacterBooks':
          _standaloneCharacterBooks.map(bookMap).toList(),
      'personas': _personas.map((p) => p.toMap()).toList(),
      'startScenarios': _startScenarios.map((s) => s.toMap()).toList(),
      'coverImages': _coverImages.map(imageMap).toList(),
      'additionalImages': _additionalImages.map(imageMap).toList(),
      'backgroundImages': _backgroundImages.map(imageMap).toList(),
      'emotionImages': _emotionImages.map(imageMap).toList(),
      'emotionMode': _emotionMode.name,
      'emotionInstructions': _emotionInstructions,
      'communityName': _communityNameController.text,
      'communityMood': _communityMoodController.text,
      'communityLanguage': _communityLanguageController.text,
      'worldStartDate': _worldStartDate?.toIso8601String(),
    };
  }

  void _autoSave() {
    if (_isLoading || _isSaving) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 300), _writeDraft);
  }

  Future<void> _writeDraft() async {
    try {
      final key = _getAutoSaveKey();
      final edits = {
        for (final field in _draftData().entries)
          if (_originalFields[field.key] != jsonEncode(field.value)) field.key,
      };
      if (edits.isEmpty) {
        await _prefs.remove(key);
        return;
      }
      final data = _draftData(includeBytes: true);
      if (_isEditMode) {
        // Moving a book or selecting a cover involves both halves of the pair.
        for (final pair in const [
          ['folders', 'standaloneCharacterBooks'],
          ['coverImages', 'selectedCoverImageId'],
        ]) {
          if (pair.any(edits.contains)) edits.addAll(pair);
        }
        data['editedFields'] = edits.toList();
      }
      data['timestamp'] = DateTime.now().toIso8601String();
      await _prefs.setString(key, jsonEncode(data));
    } catch (error) {
      debugPrint('Could not save character draft: $error');
    }
  }

  void _restoreDraft(Map<String, dynamic> data) {
    // Keep changes made by the agent or another screen to untouched fields.
    // Older drafts contain a full snapshot without an edit list.
    if (_isEditMode && data['editedFields'] is List) {
      final edits = (data['editedFields'] as List).cast<String>().toSet();
      data = {
        ..._draftData(includeBytes: true),
        for (final key in edits)
          if (data.containsKey(key)) key: data[key],
      };
    }

    List<T> readList<T>(Object? value, T Function(Map<String, dynamic>) read) =>
        (value as List? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(read)
            .toList();

    CoverImage readImage(Map<String, dynamic> map) {
      final raw = map['image_data'];
      if (raw is String) {
        map['image_data'] = base64Decode(raw);
      } else if (raw is List) {
        // Older drafts serialized Uint8List as JSON arrays.
        map['image_data'] = Uint8List.fromList(raw.cast<int>());
      }
      return CoverImage.fromMap(map);
    }

    CharacterBook readBook(Map<String, dynamic> map) =>
        CharacterBook.fromMap(map)
          ..images.addAll(readList(map['images'], readImage));

    // Decode the entire draft before changing any live editor state.
    final folders = readList(
      data['folders'],
      (map) =>
          CharacterBookFolder.fromMap(map)
            ..characterBooks.addAll(readList(map['characterBooks'], readBook)),
    );
    final books = readList(data['standaloneCharacterBooks'], readBook);
    final personas = readList(data['personas'], Persona.fromMap);
    final scenarios = readList(data['startScenarios'], StartScenario.fromMap);
    final covers = readList(data['coverImages'], readImage);
    final additional = readList(data['additionalImages'], readImage);
    final backgrounds = readList(data['backgroundImages'], readImage);
    final emotions = readList(data['emotionImages'], readImage);
    final fields = {
      _nameController: data['name'] as String? ?? '',
      _nicknameController: data['nickname'] as String? ?? '',
      _creatorNotesController: data['creatorNotes'] as String? ?? '',
      _keywordsController: data['keywords'] as String? ?? '',
      _descriptionController: data['description'] as String? ?? '',
      _communityNameController: data['communityName'] as String? ?? '',
      _communityMoodController: data['communityMood'] as String? ?? '',
      _communityLanguageController: data['communityLanguage'] as String? ?? '',
    };
    final selected = data['selectedCoverImageId'] as int?;
    final mode = EmotionMode.fromName(data['emotionMode'] as String?);
    final instructions = data['emotionInstructions'] as String?;
    final date = data['worldStartDate'] as String?;

    fields.forEach((controller, text) => controller.text = text);
    _selectedCoverImageId = selected;
    _emotionMode = mode;
    _emotionInstructions = instructions;
    _worldStartDate = date == null ? null : DateTime.tryParse(date);
    _folders
      ..clear()
      ..addAll(folders);
    _standaloneCharacterBooks
      ..clear()
      ..addAll(books);
    _personas
      ..clear()
      ..addAll(personas);
    _startScenarios
      ..clear()
      ..addAll(scenarios);
    _coverImages
      ..clear()
      ..addAll(covers);
    _additionalImages
      ..clear()
      ..addAll(additional);
    _backgroundImages
      ..clear()
      ..addAll(backgrounds);
    _emotionImages
      ..clear()
      ..addAll(emotions);
  }

  Future<void> _checkAndRestoreAutoSave() async {
    try {
      final prefs = _prefs;
      final autoSaveData = prefs.getString(_getAutoSaveKey());

      if (autoSaveData == null) return;

      final data = jsonDecode(autoSaveData) as Map<String, dynamic>;
      final timestamp = DateTime.parse(data['timestamp'] as String);

      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final message = l10n.characterEditDraftFoundContent(
        _formatTimestamp(timestamp, l10n),
      );
      setState(() => _choosingDraft = true);
      final choice = await showDialog<_DraftAction>(
        context: context,
        builder:
            (dialogContext) => AlertDialog(
              scrollable: true,
              title: Text(l10n.characterEditDraftFoundTitle),
              content: Text(
                _isEditMode
                    ? '$message\n\n${l10n.characterEditDraftConflictHint}'
                    : message,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(l10n.commonCancel),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(dialogContext).colorScheme.error,
                  ),
                  onPressed:
                      () => Navigator.pop(dialogContext, _DraftAction.discard),
                  child: Text(l10n.characterEditDiscardDraft),
                ),
                FilledButton(
                  onPressed:
                      () => Navigator.pop(dialogContext, _DraftAction.restore),
                  child: Text(l10n.characterEditDraftLoad),
                ),
              ],
            ),
      );
      if (!mounted) return;
      switch (choice) {
        case _DraftAction.restore:
          _restoreDraft(data);
        case _DraftAction.discard:
          await prefs.remove(_getAutoSaveKey());
        case null:
          // Do not let an empty editor overwrite the draft after cancellation.
          await Navigator.maybePop(context);
      }
    } catch (e) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(
          context,
        ).characterEditDataLoadFailed(e.toString()),
      );
    }
  }

  String _formatTimestamp(DateTime timestamp, AppLocalizations l10n) {
    final now = DateTime.now();
    final diff = now.difference(timestamp);

    if (diff.inMinutes < 1) {
      return l10n.characterEditJustNow;
    } else if (diff.inHours < 1) {
      return l10n.characterEditMinutesAgo(diff.inMinutes);
    } else if (diff.inDays < 1) {
      return l10n.characterEditHoursAgo(diff.inHours);
    } else {
      return l10n.characterEditDaysAgo(diff.inDays);
    }
  }

  Future<void> _clearAutoSave() async {
    try {
      final prefs = _prefs;
      await prefs.remove(_getAutoSaveKey());
    } catch (e) {
      debugPrint('자동 저장 데이터 삭제 실패: $e');
    }
  }

  Future<void> _handleSave() async {
    if (_isLoading || _isSaving) return;
    // 현재 포커스된 EditText의 값을 커밋하기 위해 포커스 해제
    FocusScope.of(context).unfocus();
    await Future.delayed(Duration.zero);
    if (!mounted || _isLoading || _isSaving) return;

    // 이름만 필수로 체크
    if (_nameController.text.trim().isEmpty) {
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).characterEditNameRequired,
      );
      return;
    }

    _draftTimer?.cancel();
    setState(() {
      _isLoading = true;
      _isSaving = true; // 저장 시작
    });

    try {
      await _writeDraft();
      if (!mounted) return;
      final tags =
          _keywordsController.text
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
      String? optional(TextEditingController field) =>
          field.text.isEmpty ? null : field.text;
      await CharacterSaveService.save(
        character: Character(
          id: widget.characterId,
          name: _nameController.text,
          nickname: optional(_nicknameController),
          creatorNotes: optional(_creatorNotesController),
          tags: tags,
          description: optional(_descriptionController),
          selectedCoverImageId: _selectedCoverImageId,
          communityName: optional(_communityNameController),
          communityMood: optional(_communityMoodController),
          communityLanguage: optional(_communityLanguageController),
          worldStartDate: _worldStartDate,
          emotionMode: _emotionMode,
          emotionInstructions: _emotionInstructions,
          sourceData: _sourceData,
          risuDisplay: _risuDisplay,
        ),
        folders: _folders,
        standaloneBooks: _standaloneCharacterBooks,
        personas: _personas,
        scenarios: _startScenarios,
        covers: _coverImages,
        additional: _additionalImages,
        backgrounds: _backgroundImages,
        emotions: _emotionImages,
      );

      // 저장 성공 시 자동 저장 데이터 삭제
      await _clearAutoSave();

      if (mounted) {
        setState(() {
          _isLoading = false;
          _isSaving = false;
        });

        final l10n = AppLocalizations.of(context);
        CommonDialog.showSnackBar(
          context: context,
          message:
              _isEditMode
                  ? l10n.characterEditUpdated
                  : l10n.characterEditCreated,
        );
        Navigator.pop(context, true); // true를 반환하여 목록 새로고침 유도
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).characterEditSaveFailed(e.toString()),
        );
        setState(() {
          _isLoading = false;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Stack(
      children: [
        Scaffold(
          appBar: CommonAppBar(
        title: _isEditMode ? l10n.characterEditTitleEdit : l10n.characterEditTitleNew,
        actions: [
          CommonAppBarIconButton(
            icon: Icons.check,
            onPressed: _handleSave,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(UIConstants.tabBarHeight),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            overlayColor: WidgetStateProperty.all(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            tabs: [
              Tab(text: l10n.characterEditTabProfile),
              Tab(text: l10n.characterEditTabCharacter),
              Tab(text: l10n.characterEditTabLorebook),
              Tab(text: l10n.characterEditTabPersona),
              Tab(text: l10n.characterEditTabStartSetting),
              Tab(text: l10n.characterEditTabCoverImage),
              Tab(text: l10n.characterEditTabBackgroundImage),
              Tab(text: l10n.characterEditTabAdditionalImage),
              Tab(text: l10n.characterEditTabEmotionImage),
              const Tab(text: 'SNS'),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildProfileTab(),
          _buildDetailSettingsTab(),
          CharacterBookTab(
            folders: _folders,
            standaloneCharacterBooks: _standaloneCharacterBooks,
            characterName: _nameController.text,
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          PersonaTab(
            personas: _personas,
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          StartScenarioTab(
            startScenarios: _startScenarios,
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          CoverImageTab(
            coverImages: _coverImages,
            selectedCoverImageId: _selectedCoverImageId,
            characterName: _nameController.text,
            onSelectedCoverImageChanged: (id) {
              setState(() => _selectedCoverImageId = id);
              _autoSave();
            },
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          BackgroundImageTab(
            images: _backgroundImages,
            characterName: _nameController.text,
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          AdditionalImageTab(
            images: _additionalImages,
            characterName: _nameController.text,
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          AdditionalImageTab(
            images: _emotionImages,
            characterName: _nameController.text,
            imageType: 'emotion',
            title: l10n.emotionImageTitle,
            titleHelp: l10n.emotionImageTitleHelp,
            emptyText: l10n.emotionImageEmpty,
            addLabel: l10n.emotionImageAddButton,
            header: EmotionSettingsSection(
              mode: _emotionMode,
              instructions: _emotionInstructions,
              onModeChanged: (mode) {
                setState(() => _emotionMode = mode);
                _autoSave();
              },
              onInstructionsChanged: (text) {
                setState(() => _emotionInstructions = text);
                _autoSave();
              },
            ),
            onUpdate: () {
              setState(() {});
              _autoSave();
            },
          ),
          _buildOtherTab(),
        ],
      ),
        ),
        // 로딩 인디케이터
        if (_isLoading && !_choosingDraft)
          Container(
            color: Colors.black54,
            child: const Center(
              child: CircularProgressIndicator(),
            ),
          ),
      ],
    );
  }

  Future<void> _pickWorldStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _worldStartDate ?? DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() => _worldStartDate = picked);
      _autoSave();
    }
  }

  Widget _buildOtherTab() {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CommonTitleMedium(
            text: l10n.characterEditWorldDateTitle,
            helpMessage: l10n.characterEditWorldDateHelp,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickWorldStartDate,
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text(
                    _worldStartDate != null
                        ? '${_worldStartDate!.year}년 ${_worldStartDate!.month}월 ${_worldStartDate!.day}일'
                        : l10n.characterEditWorldDateHint,
                  ),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                  ),
                ),
              ),
              if (_worldStartDate != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: l10n.characterEditWorldDateClear,
                  onPressed: () {
                    setState(() => _worldStartDate = null);
                    _autoSave();
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 24),
          CommonTitleMedium(
            text: 'SNS',
            helpMessage: l10n.characterEditSnsHelp,
          ),
          const SizedBox(height: 16),
          CommonCustomTextField(
            controller: _communityNameController,
            label: l10n.characterEditSnsBoardNameLabel,
            hintText: l10n.characterEditSnsBoardHint,
          ),
          const SizedBox(height: 16),
          CommonCustomTextField(
            controller: _communityMoodController,
            label: l10n.characterEditSnsBoardMoodLabel,
            hintText: l10n.characterEditSnsToneHint,
            maxLines: null,
          ),
          const SizedBox(height: 16),
          CommonCustomTextField(
            controller: _communityLanguageController,
            label: l10n.characterEditSnsBoardLanguageLabel,
            hintText: l10n.characterEditSnsLanguageHint,
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTab() {
    final l10n = AppLocalizations.of(context);
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(UIConstants.spacing20),
        children: [
          CommonCustomTextField(
            controller: _nameController,
            label: l10n.characterEditNameLabel,
            helpText: l10n.characterEditNameHelpText,
            hintText: l10n.characterEditNameHintText,
            maxLines: null,
            showCounter: true,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return l10n.characterEditNameRequired;
              }
              return null;
            },
          ),
          const SizedBox(height: UIConstants.spacing20),
          CommonCustomTextField(
            controller: _nicknameController,
            label: l10n.characterEditNicknameLabel,
            helpText: l10n.characterEditNicknameHelp,
            hintText: l10n.characterEditNicknameHint,
            maxLines: null,
            showCounter: true,
          ),
          const SizedBox(height: UIConstants.spacing20),
          CommonCustomTextField(
            controller: _creatorNotesController,
            label: l10n.characterEditTaglineLabel,
            helpText: l10n.characterEditTaglineHelp,
            hintText: l10n.characterEditTaglineHint,
            maxLines: null,
            showCounter: true,
          ),
          const SizedBox(height: UIConstants.spacing20),
          CommonCustomTextField(
            controller: _keywordsController,
            label: l10n.characterEditKeywordsLabel,
            helpText: l10n.characterEditKeywordsHelp,
            hintText: l10n.characterEditKeywordsHint,
            maxLines: null,
            showCounter: true,
          ),
        ],
      ),
    );
  }

  Widget _buildDetailSettingsTab() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(UIConstants.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CommonTitleMedium(text: l10n.characterEditWorldSetting),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        content: Text(l10n.characterEditWorldSettingHelp),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(l10n.commonConfirm),
                          ),
                        ],
                      ),
                    );
                  },
                  child: Icon(
                    Icons.help_outline,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _descriptionController,
                  builder: (context, value, child) {
                    final tokenizer = context.watch<TokenizerProvider>().selectedTokenizer;
                    final tokenCount = TokenCounter.estimateTokenCount(value.text, tokenizer: tokenizer);
                    return Text(
                      '$tokenCount token',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: CommonEditText(
              controller: _descriptionController,
              hintText: l10n.characterEditWorldSettingHint,
              size: CommonEditTextSize.medium,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
            ),
          ),
        ],
      ),
    );
  }

}
