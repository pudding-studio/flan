import 'dart:convert';
import 'persona.dart';
import 'start_scenario.dart';
import 'character_book_folder.dart';
import 'cover_image.dart';
import 'emotion_mode.dart';

class Character {
  final int? id;
  final String name;
  final String? nickname;
  final String? creatorNotes;
  final List<String> tags;
  final String? description;
  final int? selectedCoverImageId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDraft;
  final int? sortOrder;
  final String? communityName;
  final String? communityMood;
  final String? communityLanguage;
  final DateTime? worldStartDate;
  final EmotionMode emotionMode;

  /// Overrides [EmotionMode.defaultInstructions] when set.
  final String? emotionInstructions;

  /// Static Risu display rules, styles and defaults, separate from the prompt.
  final String? sourceData;
  final String? risuDisplay;

  Character({
    this.id,
    required this.name,
    this.nickname,
    this.creatorNotes,
    List<String>? tags,
    this.description,
    this.selectedCoverImageId,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.isDraft = false,
    this.sortOrder,
    this.communityName,
    this.communityMood,
    this.communityLanguage,
    this.worldStartDate,
    this.emotionMode = EmotionMode.none,
    this.emotionInstructions,
    this.sourceData,
    this.risuDisplay,
  })  : tags = tags ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Character.fromMap(Map<String, dynamic> map) {
    List<String> parsedTags = [];
    if (map['tags'] != null) {
      final tagsData = map['tags'];
      if (tagsData is String && tagsData.isNotEmpty) {
        try {
          final decoded = json.decode(tagsData);
          if (decoded is List) {
            parsedTags = decoded.cast<String>();
          }
        } catch (e) {
          // JSON 파싱 실패 시 빈 배열 사용
          parsedTags = [];
        }
      }
    }

    return Character(
      id: map['id'] as int?,
      name: map['name'] as String,
      nickname: map['nickname'] as String?,
      creatorNotes: map['creator_notes'] as String?,
      tags: parsedTags,
      description: map['description'] as String?,
      selectedCoverImageId: map['selected_cover_image_id'] != null
          ? int.tryParse(map['selected_cover_image_id'].toString())
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isDraft: (map['is_draft'] as int) == 1,
      sortOrder: map['sort_order'] as int?,
      communityName: map['community_name'] as String?,
      communityMood: map['community_mood'] as String?,
      communityLanguage: map['community_language'] as String?,
      worldStartDate: map['world_start_date'] != null
          ? DateTime.tryParse(map['world_start_date'] as String)
          : null,
      emotionMode: EmotionMode.fromName(map['emotion_mode'] as String?),
      emotionInstructions: map['emotion_instructions'] as String?,
      sourceData: map['source_data'] as String?,
      risuDisplay: map['risu_display'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'nickname': nickname,
      'creator_notes': creatorNotes,
      'tags': json.encode(tags),
      'description': description,
      'selected_cover_image_id': selectedCoverImageId?.toString(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'is_draft': isDraft ? 1 : 0,
      'sort_order': sortOrder,
      'community_name': communityName,
      'community_mood': communityMood,
      'community_language': communityLanguage,
      'world_start_date': worldStartDate?.toIso8601String(),
      'emotion_mode': emotionMode.name,
      'emotion_instructions': emotionInstructions,
      'source_data': sourceData,
      'risu_display': risuDisplay,
    };
  }

  Character copyWith({
    int? id,
    String? name,
    String? nickname,
    String? creatorNotes,
    List<String>? tags,
    String? description,
    int? selectedCoverImageId,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDraft,
    int? sortOrder,
    Object? communityName = _sentinel,
    Object? communityMood = _sentinel,
    Object? communityLanguage = _sentinel,
    Object? worldStartDate = _sentinel,
    EmotionMode? emotionMode,
    Object? emotionInstructions = _sentinel,
    String? sourceData,
    Object? risuDisplay = _sentinel,
  }) {
    return Character(
      id: id ?? this.id,
      name: name ?? this.name,
      nickname: nickname ?? this.nickname,
      creatorNotes: creatorNotes ?? this.creatorNotes,
      tags: tags ?? this.tags,
      description: description ?? this.description,
      selectedCoverImageId: selectedCoverImageId ?? this.selectedCoverImageId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDraft: isDraft ?? this.isDraft,
      sortOrder: sortOrder ?? this.sortOrder,
      communityName: communityName == _sentinel
          ? this.communityName
          : communityName as String?,
      communityMood: communityMood == _sentinel
          ? this.communityMood
          : communityMood as String?,
      communityLanguage: communityLanguage == _sentinel
          ? this.communityLanguage
          : communityLanguage as String?,
      worldStartDate: worldStartDate == _sentinel
          ? this.worldStartDate
          : worldStartDate as DateTime?,
      emotionMode: emotionMode ?? this.emotionMode,
      emotionInstructions: emotionInstructions == _sentinel
          ? this.emotionInstructions
          : emotionInstructions as String?,
      sourceData: sourceData ?? this.sourceData,
      risuDisplay: risuDisplay == _sentinel
          ? this.risuDisplay
          : risuDisplay as String?,
    );
  }

  static const _sentinel = Object();

  Map<String, dynamic> toJson({
    List<Persona>? personas,
    List<StartScenario>? startScenarios,
    List<CharacterBookFolder>? characterBookFolders,
    List<CharacterBook>? standaloneCharacterBooks,
    List<CoverImage>? coverImages,
  }) {
    return {
      'format': 'flan_v1',
      'name': name,
      'nickname': nickname,
      'creatorNotes': creatorNotes,
      'tags': tags,
      'description': description,
      'selectedCoverImageId': selectedCoverImageId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isDraft': isDraft,
      'sortOrder': sortOrder,
      'communityName': communityName,
      'communityMood': communityMood,
      'communityLanguage': communityLanguage,
      'worldStartDate': worldStartDate?.toIso8601String(),
      'emotionMode': emotionMode.name,
      'emotionInstructions': emotionInstructions,
      if (sourceData != null) 'sourceData': sourceData,
      if (risuDisplay != null) 'risuDisplay': risuDisplay,
      'personas': personas?.map((p) => p.toJson()).toList(),
      'startScenarios': startScenarios?.map((s) => s.toJson()).toList(),
      'characterBookFolders': characterBookFolders?.map((f) => f.toJson()).toList(),
      'standaloneCharacterBooks': standaloneCharacterBooks?.map((l) => l.toJson()).toList(),
      'coverImages': coverImages?.map((c) => c.toJson()).toList(),
    };
  }

  factory Character.fromJson(Map<String, dynamic> json) {
    List<String> parsedTags = [];
    if (json['tags'] != null) {
      parsedTags = (json['tags'] as List).cast<String>();
    }

    return Character(
      name: json['name'] as String,
      nickname: json['nickname'] as String?,
      creatorNotes: json['creatorNotes'] as String?,
      tags: parsedTags,
      description: json['description'] as String?,
      selectedCoverImageId: json['selectedCoverImageId'] as int?,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
      isDraft: json['isDraft'] as bool? ?? false,
      sortOrder: json['sortOrder'] as int?,
      communityName: json['communityName'] as String?,
      communityMood: json['communityMood'] as String?,
      communityLanguage: json['communityLanguage'] as String?,
      worldStartDate: json['worldStartDate'] != null
          ? DateTime.tryParse(json['worldStartDate'] as String)
          : null,
      emotionMode: EmotionMode.fromName(json['emotionMode'] as String?),
      emotionInstructions: json['emotionInstructions'] as String?,
      sourceData: json['sourceData'] as String?,
      risuDisplay: json['risuDisplay'] as String?,
    );
  }
}
