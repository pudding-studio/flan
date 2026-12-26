import 'package:flan/utils/metadata_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('empty character tags do not stop chat or diary rendering', () {
    const raw = '본문【👤|】【👥】【👤|||】【👥|   】【👤|👔:coat】【👥|📝:note】';
    expect(MetadataParser.parseCharacterTags(raw), isEmpty);
    expect(MetadataParser.removeMetadataTags(raw), '본문');
  });

  test('keep nearby names and parse both separated and joined fields', () {
    final tags = MetadataParser.parseCharacterTags(
      '【👤| 민지 |👔:재킷|📝:회의 중】【👥|】【👥|Kai👔:blue📝:outside】',
    );
    expect(tags.map((tag) => tag.name), ['민지', 'Kai']);
    expect(tags.map((tag) => tag.isMain), [true, false]);
    expect(tags.map((tag) => tag.outfit), ['재킷', 'blue']);
    expect(tags.map((tag) => tag.memo), ['회의 중', 'outside']);
  });
}
