import '../models/chat/chat_room.dart';
import '../models/prompt/prompt_regex_rule.dart';
import 'cbs/cbs_context.dart';
import 'metadata_parser.dart';
import 'regex_processor.dart';
import 'risu_display.dart';
import 'risu_markup.dart';

/// Display transformations must never change a saved reply or the AI history.
class ChatContentFormatter {
  static String buildDisplayContent({
    required String content,
    required ChatRoom? chatRoom,
    required List<PromptRegexRule> regexRules,
    Map<String, String> imagePathMap = const {},
    Map<String, String> emotionImageMap = const {},
    String? emotion,
    RisuAssets? assets,
    RisuDisplay? display,
    CbsContext? context,
    int index = -1,
  }) {
    var text = MetadataParser.removeMetadataTags(content);
    text = RegexProcessor.apply(text, regexRules, RegexTarget.displayModify);
    if (display != null && context != null) {
      text = display.apply(text, context, index: index);
    }
    return (assets ?? RisuAssets(imagePathMap, emotions: emotionImageMap))
        .format(
          text,
          showImages: chatRoom?.showImages != false,
          emotion: emotion,
        );
  }
}
