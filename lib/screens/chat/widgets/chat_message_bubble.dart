import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/character/character.dart';
import '../../../models/character/cover_image.dart';
import '../../../models/chat/chat_message.dart';
import '../../../models/chat/chat_message_metadata.dart';
import '../../../providers/viewer_settings_provider.dart';
import '../../../utils/character_image_storage.dart';
import '../../../utils/metadata_parser.dart';
import '../../../utils/risu_markup.dart';
import '../../../widgets/common/common_character_card.dart';
import '../../../widgets/common/common_edit_text.dart';
import '../../../widgets/common/markdown_text.dart';
import '../controllers/chat_message_edit_controller.dart';

/// Single message row in the chat room conversation list.
///
/// Renders the (optional) date/time/location header, the message body —
/// either a markdown view or an inline edit field — character cards parsed
/// from the body, the per-message action toolbar, and the divider beneath.
///
/// All callbacks are required so the host owns the actual mutations
/// (DB writes, regeneration, branching, etc).
class ChatMessageBubble extends StatelessWidget {
  final ChatMessage message;
  final int index;
  final bool isLastMessage;

  /// Pre-processed text shown by the markdown view (image rewrites,
  /// regex rules, metadata tags stripped). The widget does not transform
  /// [message.content] itself, so the host can apply chat-room-specific
  /// rules consistently with search.
  final String displayContent;
  final RisuAssets? assets;

  final ChatMessageMetadata? metadata;

  /// Character metadata used only for the conversation view mode to render
  /// the avatar + name header above AI messages. Null in novel mode or when
  /// the chat room data is still loading.
  final Character? character;
  final List<CoverImage> coverImages;

  /// Map of additional-image names to local files or database references.
  /// Used by the conversation-mode renderer to find per-speaker
  /// avatars of the form `${speakerName}_default`.
  final Map<String, String> additionalImagePathMap;

  final ChatMessageEditController? editController;
  bool get isEditing => editController != null;

  final bool isSummaryThreshold;
  final bool isSummarized;

  final bool isSearchMatch;
  final bool isCurrentSearchMatch;
  final int currentOccurrenceInMsg;
  final String? searchQuery;
  final GlobalKey? searchHighlightKey;

  final VoidCallback onTogglePin;

  /// Summarizes from the start or the previous pin up to this message.
  final VoidCallback onSummarizeUpTo;
  final VoidCallback onShowUsage;
  final VoidCallback onCancelEdit;
  final VoidCallback onSaveEdit;
  final VoidCallback onStartEdit;
  final VoidCallback onCreateBranch;
  final VoidCallback onDelete;
  final VoidCallback onResendOrRegenerate;

  /// Switches a regenerated AI message to the reply at the given index.
  final ValueChanged<int> onSelectVersion;

  const ChatMessageBubble({
    super.key,
    required this.message,
    required this.index,
    required this.isLastMessage,
    required this.displayContent,
    this.assets,
    required this.metadata,
    required this.character,
    required this.coverImages,
    required this.additionalImagePathMap,
    required this.editController,
    required this.isSummaryThreshold,
    required this.isSummarized,
    required this.isSearchMatch,
    required this.isCurrentSearchMatch,
    required this.currentOccurrenceInMsg,
    required this.searchQuery,
    required this.searchHighlightKey,
    required this.onTogglePin,
    required this.onSummarizeUpTo,
    required this.onShowUsage,
    required this.onCancelEdit,
    required this.onSaveEdit,
    required this.onStartEdit,
    required this.onCreateBranch,
    required this.onDelete,
    required this.onResendOrRegenerate,
    required this.onSelectVersion,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == MessageRole.user;
    final hasUsageMetadata = !isUser && message.usageMetadata != null;
    final hasMetadata = !isUser &&
        metadata != null &&
        (metadata!.date != null ||
            metadata!.time != null ||
            metadata!.location != null);
    final viewer = context.watch<ViewerSettingsProvider>();
    final theme = Theme.of(context);
    final characterTags = MetadataParser.parseCharacterTags(message.content);

    return Column(
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: 16 + viewer.paragraphWidth,
            vertical: 0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message.isSystem || message.speakerName.isNotEmpty)
                Text(message.isSystem
                    ? AppLocalizations.of(context).promptTemplateSystem
                    : message.speakerName,
                    style: theme.textTheme.labelMedium),
              if (hasMetadata)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ChatMessageMetadataHeader(metadata: metadata!),
                ),
              if (isEditing)
                ConstrainedBox(
                  key: editController!.fieldKey,
                  constraints: BoxConstraints(maxHeight: editController!.maxFieldHeight),
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: editController!.onFieldResize,
                    child: CommonEditText(
                      controller: editController!.input,
                      focusNode: editController!.focusNode,
                      size: CommonEditTextSize.small,
                      maxLines: null,
                    ),
                  ),
                )
              else if ((viewer.viewMode == ChatViewMode.conversation ||
                      viewer.viewMode == ChatViewMode.combination) &&
                  !RisuAssets.hasHtml(displayContent))
                _ConversationContent(
                  isUser: isUser,
                  mode: viewer.viewMode,
                  assets: assets,
                  displayContent: displayContent,
                  character: character,
                  coverImages: coverImages,
                  additionalImagePathMap: additionalImagePathMap,
                  viewer: viewer,
                  isSearchMatch: isSearchMatch,
                  isCurrentSearchMatch: isCurrentSearchMatch,
                  currentOccurrenceInMsg: currentOccurrenceInMsg,
                  searchQuery: searchQuery,
                  searchHighlightKey: searchHighlightKey,
                  characterTags: characterTags,
                )
              else ...[
                MarkdownText(
                  assets: assets,
                  text: RisuAssets.hasHtml(displayContent)
                      ? displayContent
                      : _ConversationContent.stripSpeakerPrefixes(displayContent),
                  baseStyle: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: viewer.fontSize,
                    height: viewer.lineHeight,
                  ),
                  textAlign: viewer.textAlign,
                  paragraphSpacing: viewer.paragraphSpacing,
                  highlightQuery: isSearchMatch ? searchQuery : null,
                  highlightColor: isSearchMatch
                      ? theme.colorScheme.tertiary.withValues(alpha: 0.35)
                      : null,
                  currentHighlightColor: isCurrentSearchMatch
                      ? theme.colorScheme.tertiary.withValues(alpha: 0.7)
                      : null,
                  currentOccurrence: currentOccurrenceInMsg,
                  highlightKey: isCurrentSearchMatch ? searchHighlightKey : null,
                ),
                if (characterTags.isNotEmpty) const SizedBox(height: 4),
                ...characterTags.map(
                  (tag) => CommonCharacterCard(tag: tag, fontSize: viewer.fontSize),
                ),
              ],
              const SizedBox(height: 0),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (hasUsageMetadata)
                    _CompactIconButton(
                      icon: Icons.bar_chart,
                      onPressed: onShowUsage,
                    ),
                  if (hasMetadata)
                    _CompactIconButton(
                      icon: metadata!.isPinned
                          ? Icons.push_pin
                          : Icons.push_pin_outlined,
                      color: metadata!.isPinned
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.4),
                      onPressed: onTogglePin,
                    ),
                  if (hasMetadata)
                    _CompactIconButton(
                      icon: Icons.summarize_outlined,
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.4),
                      onPressed: onSummarizeUpTo,
                    ),
                  if (!isUser && message.versionCount > 1 && !isEditing)
                    _VersionSelector(
                      index: message.versionIndex,
                      count: message.versionCount,
                      onSelect: onSelectVersion,
                    ),
                  const Spacer(),
                  if (isEditing) ...[
                    _CompactIconButton(icon: Icons.close, onPressed: onCancelEdit),
                    _CompactIconButton(icon: Icons.check, onPressed: onSaveEdit),
                  ] else ...[
                    _CompactIconButton(
                      icon: Icons.copy_outlined,
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: message.content),
                      ),
                    ),
                    _CompactIconButton(
                      icon: Icons.edit_outlined,
                      onPressed: onStartEdit,
                    ),
                    _CompactIconButton(
                      icon: Icons.call_split,
                      onPressed: onCreateBranch,
                    ),
                    _CompactIconButton(
                      icon: Icons.delete_outline,
                      onPressed: onDelete,
                    ),
                    if (isLastMessage)
                      _CompactIconButton(
                        icon: Icons.refresh,
                        onPressed: onResendOrRegenerate,
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 0, bottom: 8),
          child: Divider(
            height: 1,
            thickness: isSummaryThreshold ? 1.5 : 1,
            color: isSummaryThreshold
                ? theme.colorScheme.primary
                : isSummarized
                    ? theme.colorScheme.secondary
                    : theme.colorScheme.outlineVariant,
          ),
        ),
      ],
    );
  }
}

/// Date / time / location label rendered above an AI message that has
/// metadata attached. Splits a comma-separated location into main /
/// secondary lines so the right-hand column doesn't overflow.
class ChatMessageMetadataHeader extends StatelessWidget {
  final ChatMessageMetadata metadata;

  const ChatMessageMetadataHeader({super.key, required this.metadata});

  static List<String> _localizedDayNames(AppLocalizations l10n) => [
        l10n.chatRoomDayMon,
        l10n.chatRoomDayTue,
        l10n.chatRoomDayWed,
        l10n.chatRoomDayThu,
        l10n.chatRoomDayFri,
        l10n.chatRoomDaySat,
        l10n.chatRoomDaySun,
      ];

  static String _formatDateTime(
    AppLocalizations l10n,
    String? date,
    String? time,
  ) {
    final dayNames = _localizedDayNames(l10n);
    final parts = <String>[];
    if (date != null) {
      final segments = date.split('.');
      if (segments.length == 3) {
        final year = int.tryParse(segments[0]);
        final month = int.tryParse(segments[1]);
        final day = int.tryParse(segments[2]);
        if (year != null && month != null && day != null) {
          final dt = DateTime(year, month, day);
          final dayName = dayNames[dt.weekday - 1];
          parts.add('$year.$month.$day($dayName)');
        } else {
          parts.add(date);
        }
      } else {
        parts.add(date);
      }
    }
    if (time != null) {
      final timeParts = time.split(':');
      if (timeParts.length == 2) {
        final hour = int.tryParse(timeParts[0]);
        if (hour != null) {
          final period =
              (hour >= 6 && hour < 18) ? l10n.chatRoomDay : l10n.chatRoomNight;
          parts.add('$time($period)');
        } else {
          parts.add(time);
        }
      } else {
        parts.add(time);
      }
    }
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final hasDateTime = metadata.date != null || metadata.time != null;
    final location = metadata.location;

    String? locationMain;
    String? locationSub;
    if (location != null) {
      final commaIndex = location.indexOf(',');
      if (commaIndex != -1) {
        locationMain = location.substring(0, commaIndex).trim();
        locationSub = location.substring(commaIndex + 1).trim();
      } else {
        locationMain = location;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (hasDateTime)
              Text(
                _formatDateTime(l10n, metadata.date, metadata.time),
                style: metaStyle,
              )
            else
              const SizedBox.shrink(),
            if (locationMain != null)
              Flexible(
                child: Text(
                  locationMain,
                  style: metaStyle,
                  textAlign: TextAlign.end,
                ),
              ),
          ],
        ),
        if (locationSub != null)
          Align(
            alignment: Alignment.centerRight,
            child: Text(locationSub, style: metaStyle),
          ),
      ],
    );
  }
}

/// `‹ 2/3 ›` switcher between the replies of a regenerated message.
class _VersionSelector extends StatelessWidget {
  final int index;
  final int count;
  final ValueChanged<int> onSelect;

  const _VersionSelector({
    required this.index,
    required this.count,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CompactIconButton(
          icon: Icons.chevron_left,
          color: index > 0 ? null : disabled,
          onPressed: () {
            if (index > 0) onSelect(index - 1);
          },
        ),
        Text(
          '${index + 1}/$count',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        _CompactIconButton(
          icon: Icons.chevron_right,
          color: index < count - 1 ? null : disabled,
          onPressed: () {
            if (index < count - 1) onSelect(index + 1);
          },
        ),
      ],
    );
  }
}

class _CompactIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;

  const _CompactIconButton({
    required this.icon,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18, color: color),
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(),
      visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
    );
  }
}

enum _ConvSegmentType { dialogue, narrative }

class _ConvSegment {
  final _ConvSegmentType type;
  final String text;
  final String? speaker;
  const _ConvSegment(this.type, this.text, [this.speaker]);
}

/// Conversation-mode renderer for a single chat message.
///
/// Splits the AI message body into alternating dialogue bubbles (lines
/// beginning with a quote character) and narrative paragraphs, and prefixes
/// the whole block with an avatar + character name header. User messages
/// render as a single right-aligned bubble.
class _ConversationContent extends StatelessWidget {
  final bool isUser;
  final ChatViewMode mode;
  final String displayContent;
  final RisuAssets? assets;
  final Character? character;
  final List<CoverImage> coverImages;
  final Map<String, String> additionalImagePathMap;
  final ViewerSettingsProvider viewer;
  final bool isSearchMatch;
  final bool isCurrentSearchMatch;
  final int currentOccurrenceInMsg;
  final String? searchQuery;
  final GlobalKey? searchHighlightKey;
  final List<CharacterTag> characterTags;

  const _ConversationContent({
    required this.isUser,
    required this.mode,
    required this.displayContent,
    required this.assets,
    required this.character,
    required this.coverImages,
    required this.additionalImagePathMap,
    required this.viewer,
    required this.isSearchMatch,
    required this.isCurrentSearchMatch,
    required this.currentOccurrenceInMsg,
    required this.searchQuery,
    required this.searchHighlightKey,
    required this.characterTags,
  });

  static const Set<String> _openingQuotes = {
    '"', '\u201C', '\u201F', '\u2033',
    "'", '\u2018', '\u201B',
    '\u300C', '\u300E', '\u300A', '\u3008',
  };

  /// Tries to split a line formatted as `SpeakerName|"dialogue"` into its
  /// (speaker, body) parts. Returns null when the line doesn't match.
  ///
  /// The speaker portion must be non-empty, contain no pipe, and be ≤ 30
  /// characters so narrative prose containing a stray `|` is not mistaken for
  /// a speaker prefix. The body portion must begin with an opening-quote
  /// character.
  static (String speaker, String body)? _parseSpeakerLine(String trimmed) {
    final pipeIndex = trimmed.indexOf('|');
    if (pipeIndex <= 0 || pipeIndex > 30) return null;
    final speaker = trimmed.substring(0, pipeIndex).trim();
    final rest = trimmed.substring(pipeIndex + 1).trim();
    if (speaker.isEmpty || rest.isEmpty) return null;
    if (!_openingQuotes.contains(rest.characters.first)) return null;
    return (speaker, rest);
  }

  /// Removes the `SpeakerName|` prefix from any dialogue lines in [text] so
  /// the novel-mode renderer shows just the quoted line. Non-matching lines
  /// are passed through unchanged, preserving indentation/leading whitespace.
  static String stripSpeakerPrefixes(String text) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      final match = _parseSpeakerLine(trimmed);
      if (match != null) lines[i] = match.$2;
    }
    return lines.join('\n');
  }

  static List<_ConvSegment> _splitSegments(String text) {
    final lines = text.split('\n');
    final segments = <_ConvSegment>[];
    final buf = StringBuffer();
    _ConvSegmentType? currentType;
    String? currentSpeaker;

    void flush() {
      final chunk = buf.toString().trim();
      final type = currentType;
      if (chunk.isNotEmpty && type != null) {
        segments.add(_ConvSegment(type, chunk, currentSpeaker));
      }
      buf.clear();
      currentSpeaker = null;
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        if (buf.isNotEmpty) buf.write('\n');
        continue;
      }
      final speakerMatch = _parseSpeakerLine(trimmed);
      final firstChar = trimmed.characters.first;
      final type = (speakerMatch != null || _openingQuotes.contains(firstChar))
          ? _ConvSegmentType.dialogue
          : _ConvSegmentType.narrative;
      final lineSpeaker = speakerMatch?.$1;
      final lineBody = speakerMatch?.$2 ?? line;

      final speakerChanged = type == _ConvSegmentType.dialogue &&
          currentType == _ConvSegmentType.dialogue &&
          currentSpeaker != lineSpeaker;
      if ((currentType != null && currentType != type) || speakerChanged) {
        flush();
      }
      currentType = type;
      if (type == _ConvSegmentType.dialogue) {
        currentSpeaker = lineSpeaker;
      }
      if (buf.isNotEmpty) buf.write('\n');
      buf.write(lineBody);
    }
    flush();
    return segments;
  }

  String? _resolveSpeakerImagePath(String? speaker) {
    if (speaker == null || speaker.isEmpty) return null;
    final key = '${speaker}_default';
    return additionalImagePathMap[key];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: viewer.fontSize,
      height: viewer.lineHeight,
    );

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: _buildMarkdown(
              context,
              displayContent,
              baseStyle?.copyWith(color: theme.colorScheme.onPrimaryContainer),
            ),
          ),
        ),
      );
    }

    final segments = _splitSegments(displayContent);
    final defaultName = character?.name ?? '';
    final headerPerBubble = mode == ChatViewMode.conversation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!headerPerBubble)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: _buildCharacterHeader(
              context,
              name: defaultName,
              speakerImagePath: null,
            ),
          ),
        if (segments.isEmpty)
          _buildMarkdown(context, displayContent, baseStyle),
        for (final seg in segments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: seg.type == _ConvSegmentType.dialogue
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (headerPerBubble)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: _buildCharacterHeader(
                            context,
                            name: (seg.speaker != null && seg.speaker!.isNotEmpty)
                                ? seg.speaker!
                                : defaultName,
                            speakerImagePath:
                                _resolveSpeakerImagePath(seg.speaker),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.only(
                          left: headerPerBubble ? 40 : 0,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: _buildMarkdown(
                            context,
                            seg.text,
                            baseStyle?.copyWith(color: theme.colorScheme.onSurface),
                          ),
                        ),
                      ),
                    ],
                  )
                : _buildMarkdown(
                    context,
                    seg.text,
                    baseStyle?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
        if (characterTags.isNotEmpty) const SizedBox(height: 4),
        ...characterTags.map(
          (tag) => CommonCharacterCard(tag: tag, fontSize: viewer.fontSize),
        ),
      ],
    );
  }

  Widget _buildCharacterHeader(
    BuildContext context, {
    required String name,
    required String? speakerImagePath,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        _SpeakerAvatar(
          assets: assets,
          speakerName: name,
          speakerImagePath: speakerImagePath,
          fallbackCoverImages: coverImages,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            name,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildMarkdown(BuildContext context, String text, TextStyle? style) {
    final theme = Theme.of(context);
    return MarkdownText(
      assets: assets,
      text: text,
      baseStyle: style,
      textAlign: viewer.textAlign,
      paragraphSpacing: viewer.paragraphSpacing,
      highlightQuery: isSearchMatch ? searchQuery : null,
      highlightColor: isSearchMatch
          ? theme.colorScheme.tertiary.withValues(alpha: 0.35)
          : null,
      currentHighlightColor: isCurrentSearchMatch
          ? theme.colorScheme.tertiary.withValues(alpha: 0.7)
          : null,
      currentOccurrence: currentOccurrenceInMsg,
      highlightKey: isCurrentSearchMatch ? searchHighlightKey : null,
    );
  }
}

/// Circular avatar for a dialogue bubble.
///
/// Resolution order:
/// 1. `speakerImagePath` — the resolved path of `${speakerName}_default` in
///    the character's additional images (when present).
/// 2. The character's first cover image with the speaker name overlaid in
///    the center — used when an additional image for this speaker doesn't
///    exist but we still want to distinguish speakers visually.
/// 3. A neutral person icon when no cover image is available.
class _SpeakerAvatar extends StatelessWidget {
  final String? speakerName;
  final RisuAssets? assets;
  final String? speakerImagePath;
  final List<CoverImage> fallbackCoverImages;

  const _SpeakerAvatar({
    required this.speakerName,
    required this.assets,
    required this.speakerImagePath,
    required this.fallbackCoverImages,
  });

  @override
  Widget build(BuildContext context) {
    if (speakerImagePath != null) {
      return FutureBuilder<Uint8List?>(
        future: assets?.loadBytes(speakerImagePath!) ??
            CharacterImageStorage.loadImage(speakerImagePath!),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return _buildFallback(context);
          return CircleAvatar(
            radius: 16,
            backgroundImage: MemoryImage(bytes),
          );
        },
      );
    }
    return _buildFallback(context);
  }

  Widget _buildFallback(BuildContext context) {
    final cover = fallbackCoverImages.isNotEmpty ? fallbackCoverImages.first : null;
    final overlay = (speakerName != null && speakerName!.isNotEmpty)
        ? _NameOverlay(name: speakerName!)
        : null;
    if (cover == null) {
      return CircleAvatar(
        radius: 16,
        backgroundColor: const Color(0xFFE0E0E0),
        child: overlay ??
            const Icon(
              Icons.person_outline,
              size: 16,
              color: Color(0xFF757575),
            ),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: cover.resolveImageData(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFE0E0E0),
            child: overlay ??
                const Icon(
                  Icons.person_outline,
                  size: 16,
                  color: Color(0xFF757575),
                ),
          );
        }
        return CircleAvatar(
          radius: 16,
          backgroundImage: MemoryImage(bytes),
          child: overlay,
        );
      },
    );
  }
}

class _NameOverlay extends StatelessWidget {
  final String name;

  const _NameOverlay({required this.name});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.45),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
