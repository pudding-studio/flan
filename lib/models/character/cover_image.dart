import 'dart:convert';
import 'dart:typed_data';

import '../../utils/character_image_storage.dart';

class CoverImage {
  final int? id; // autoincrement primary key
  final int characterId; // foreign key to character
  String name;
  int order;
  bool isExpanded;
  Uint8List? imageData; // legacy BLOB data (backward compat)
  String? path; // absolute file path (file-based storage)
  final String? sourceData;
  String imageType; // 'cover' | 'additional' | 'background' | 'characterBook' | 'emotion' | 'audio' | 'video'
  bool get isMedia => imageType == 'audio' || imageType == 'video';
  int? characterBookId; // set only when imageType == 'characterBook'

  // A tab can be remounted with existing unsaved images.
  static int nextTemporaryId(Iterable<CoverImage> images) {
    var next = -1;
    for (final image in images) {
      final id = image.id;
      if (id != null && id <= next) next = id - 1;
    }
    return next;
  }

  CoverImage({
    this.id,
    required this.characterId,
    required this.name,
    required this.order,
    this.isExpanded = false,
    this.imageData,
    this.path,
    this.sourceData,
    this.imageType = 'cover',
    this.characterBookId,
  });

  // DB에서 읽어올 때 사용
  factory CoverImage.fromMap(Map<String, dynamic> map) {
    return CoverImage(
      id: map['id'] as int?,
      characterId: map['character_id'] as int,
      name: map['name'] as String,
      order: map['order'] as int,
      isExpanded: (map['is_expanded'] as int?) == 1,
      imageData: map['image_data'] as Uint8List?,
      path: map['path'] as String?,
      sourceData: map['source_data'] as String?,
      imageType: (map['image_type'] as String?) ?? 'cover',
      characterBookId: map['character_book_id'] as int?,
    );
  }

  // DB에 저장할 때 사용
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'character_id': characterId,
      'name': name,
      'order': order,
      'is_expanded': isExpanded ? 1 : 0,
      'image_data': imageData,
      'path': path,
      'source_data': sourceData,
      'image_type': imageType,
      'character_book_id': characterBookId,
    };
  }

  CoverImage copyWith({
    int? id,
    int? characterId,
    String? name,
    int? order,
    bool? isExpanded,
    Uint8List? imageData,
    String? path,
    String? imageType,
    int? characterBookId,
  }) {
    return CoverImage(
      id: id ?? this.id,
      characterId: characterId ?? this.characterId,
      name: name ?? this.name,
      order: order ?? this.order,
      isExpanded: isExpanded ?? this.isExpanded,
      imageData: imageData ?? this.imageData,
      path: path ?? this.path,
      sourceData: sourceData,
      imageType: imageType ?? this.imageType,
      characterBookId: characterBookId ?? this.characterBookId,
    );
  }

  /// Returns image bytes from imageData (BLOB) or path (file), whichever is available.
  Future<Uint8List?> resolveImageData() async {
    if (imageData != null) return imageData;
    if (path != null) return await CharacterImageStorage.loadImage(path!);
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'characterId': characterId,
      'name': name,
      'order': order,
      'isExpanded': isExpanded,
      'imageData': imageData != null ? base64.encode(imageData!) : null,
      'path': path,
      if (sourceData != null) 'sourceData': sourceData,
      'imageType': imageType,
      'characterBookId': characterBookId,
    };
  }

  factory CoverImage.fromJson(Map<String, dynamic> json) {
    Uint8List? parsedImageData;
    final raw = json['imageData'];
    if (raw is String) {
      // base64 format (new)
      parsedImageData = base64.decode(raw);
    } else if (raw is List) {
      // raw byte array format (legacy)
      parsedImageData = Uint8List.fromList(raw.cast<int>());
    }

    return CoverImage(
      id: json['id'] as int?,
      characterId: json['characterId'] as int,
      name: json['name'] as String,
      order: json['order'] as int,
      isExpanded: json['isExpanded'] as bool? ?? false,
      imageData: parsedImageData,
      path: json['path'] as String?,
      sourceData: json['sourceData'] as String?,
      imageType: (json['imageType'] as String?) ?? 'cover',
      characterBookId: json['characterBookId'] as int?,
    );
  }
}
