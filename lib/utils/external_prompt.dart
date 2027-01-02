part of 'prompt_builder.dart';

/// Build imported presets as a sequence. An in-chat system message is
/// distinct from the leading system prompt, even if its depth exceeds the
/// available history. Native Flan prompts retain their existing turn rules.
class ExternalPrompt {
  final String system;
  final List<_Turn> _turns;

  ExternalPrompt._(this.system, this._turns);

  List<JsonMap> contents([List<ContextPdfEntry>? pdf]) {
    final output = <JsonMap>[];
    for (final turn in _turns) {
      if (pdf != null && turn.history) {
        if (pdf.isEmpty) {
          PromptBuilder._addPart(output, 'user', ContextPdf.placeholderPart());
        }
        pdf.add(ContextPdfEntry(turn.speaker, turn.text));
        continue;
      }
      output.add({
        'role': turn.role,
        'parts': [
          {'text': turn.text},
        ],
      });
    }
    return output;
  }

  static ExternalPrompt build({
    required ChatPrompt prompt,
    required JsonMap source,
    required Character character,
    required Persona? persona,
    required StartScenario? start,
    required Map<String, String> keywords,
    required CbsContext context,
    required String user,
    required List<ChatMessage> history,
    required Map<int, ChatMessageMetadata> metadata,
    required List<CharacterBook> books,
    required Map<int, String> states,
    required TokenizerType tokenizer,
    required String trigger,
    String? agentContext,
    bool includeGreeting = true,
  }) {
    final st = source['kind'] == 'st';
    final original = asObject(source['original']);
    final settings = prompt.parameters;
    final injections = <_Injection>[];
    final before = <String>[], after = <String>[];
    final regular = <CharacterBook>[];
    final named = <String, List<String>>{};
    final variables = {...context.chatVars};
    final fields = character.cardFields;
    final extensions = asObject(fields['extensions']);
    final template = original['promptTemplate'];
    String render(String raw, String role) {
      if (st) {
        raw = raw
            .replaceAll(RegExp(r'\{\{\s*if\s+'), '{{#when ')
            .replaceAll(RegExp(r'\{\{\s*else\s*\}\}'), '{{:else}}')
            .replaceAllMapped(
              RegExp(r'\{\{\s*\.([\w-]+)\s*\}\}'),
              (m) => '{{getvar::${m[1]}}}',
            );
      }
      raw = raw.replaceAllMapped(
        RegExp(r'\{\{\s*position\s*::\s*([^}]+)\}\}', caseSensitive: false),
        (m) => named[m[1]!.trim()]?.join('\n') ?? '',
      );
      final run = CbsRun(
        context.withKeywords(keywords, variables: variables),
        runVar: true,
        role: role,
      );
      return PromptBuilder.stripComments(
        cbsUnescape(CbsParser.render(raw, run)),
      );
    }

    void inject(String text, JsonMap options) {
      if (text.trim().isEmpty) return;
      final role = switch (options['role']) {
        'assistant' || 'model' || 2 => 'model',
        'user' || 1 => 'user',
        _ => 'system',
      };
      injections.add(
        _Injection(
          _Turn(role, text),
          intValue(options['injection_depth'] ?? options['depth']) ?? 4,
          intValue(options['injection_order']) ?? 100,
          injections.length,
        ),
      );
    }

    for (final book in books) {
      final raw = readSource(book.sourceData);
      final ext = asObject(raw['extensions']);
      final text =
          book.sourceData == null
              ? PromptBuilder.buildCharacterBookText([book])
              : book.content ?? '';
      final position =
          intValue(ext['position']) ??
          (raw['position'] == 'before_char' ? 0 : 1);
      final anchor = RegExp(
        r'^@@position\s+([^\r\n]+)[\r\n]*',
      ).firstMatch(text);
      if (anchor != null || position == 7) {
        final name = anchor?[1]?.trim() ?? textValue(ext['outletName']);
        if (name.isNotEmpty) {
          named
              .putIfAbsent(name, () => [])
              .add(text.substring(anchor?.end ?? 0));
        }
      } else if (position == 4) {
        inject(render(text, 'system'), ext);
      } else {
        regular.add(book);
        (position == 0 || position == 2 || position == 5 ? before : after).add(
          text,
        );
      }
    }
    keywords.addAll({
      'worldInfoBefore': before.join('\n\n'),
      'worldInfoAfter': after.join('\n\n'),
      'character_book': regular
          .map(
            (b) =>
                b.sourceData == null
                    ? PromptBuilder.buildCharacterBookText([b])
                    : b.content ?? '',
          )
          .join('\n\n'),
      if (st) 'char_description': character.description ?? '',
      for (final e in named.entries) 'outlet::${e.key}': e.value.join('\n'),
    });
    final depth = asObject(extensions['depth_prompt']);
    if (st && depth.isNotEmpty) {
      inject(render(textValue(depth['prompt']), 'system'), depth);
    }
    final sequence = <_Turn>[];
    final active = prompt.items.where(
      (item) => PromptBuilder.isItemActive(item, states),
    );
    var hasHistory = false;
    final name = PromptBuilder._userName(persona);
    final format = _HistoryFormat(
      sendChatAsSystem: settings?.sendChatAsSystem == true,
      sendName: settings?.sendName == true,
    );
    _Turn turn(String role, String speaker, String text, {bool old = false}) {
      final formatted = format.apply(role: role, speaker: speaker, text: text);
      return _Turn(
        formatted.role,
        formatted.text,
        history: old,
        speaker: speaker,
      );
    }

    final past = <_Turn>[];
    if (includeGreeting && start?.startMessage?.trim().isNotEmpty == true) {
      final greeting = render(start!.startMessage!, 'char');
      if (greeting.isNotEmpty) {
        past.add(turn('model', character.name, greeting, old: true));
      }
    }
    for (final message in history) {
      final data = readSource(message.sourceData);
      final speaker = textValue(data['name']);
      final tag =
          metadata[message.id]?.toTagString(
            worldStartDate: character.worldStartDate,
          ) ??
          '';
      final text = message.content + (tag.isEmpty ? '' : '\n$tag');
      final role =
          data['is_system'] == true
              ? 'system'
              : PromptBuilder._chatMessageRole(message);
      past.add(
        turn(
          role,
          speaker.isEmpty
              ? PromptBuilder._speakerName(message, character, persona)
              : speaker,
          text,
          old: true,
        ),
      );
    }
    final latest = turn('user', name, render(user, 'user'));
    final messages = [...past, latest];
    final selected = <_Turn>{};
    for (final item in active) {
      final meta = readSource(item.sourceData);
      final triggers = textList(meta['injection_trigger']);
      if (triggers.isNotEmpty && !triggers.contains(trigger)) continue;
      final id = meta['identifier'];
      if (item.role == PromptRole.chat) {
        hasHistory = true;
        final idx = intValue(meta['index']);
        final originalItem =
            template is List && idx != null && idx >= 0 && idx < template.length
                ? asObject(template[idx])
                : <String, dynamic>{};
        final window = asObject(meta['window']);
        final unchanged =
            window.entries.every((e) => item.toJson()[e.key] == e.value) &&
            (window.isNotEmpty ||
                item.chatSettingMode == ChatSettingMode.basic);
        int edge(Object? value, int fallback) {
          final n = intValue(value);
          if (n == null) return fallback;
          return (n < 0 ? messages.length + n : n).clamp(0, messages.length);
        }

        int first = 0, end = messages.length;
        if (!st && originalItem.isNotEmpty && unchanged) {
          if (intValue(originalItem['rangeStart']) != -1000) {
            first = edge(originalItem['rangeStart'], 0);
            end = edge(originalItem['rangeEnd'], messages.length);
          }
        } else if (item.chatSettingMode == ChatSettingMode.advanced) {
          switch (item.chatRangeType) {
            case ChatRangeType.recent:
              first = (past.length - 2 * (item.recentChatCount ?? past.length))
                  .clamp(0, past.length);
            case ChatRangeType.old:
              end = (past.length - 2 * (item.chatStartPosition ?? 0)).clamp(
                0,
                past.length,
              );
            case ChatRangeType.middle:
              first = (past.length - 2 * (item.chatEndPosition ?? past.length))
                  .clamp(0, past.length);
              end = (past.length - 2 * ((item.chatStartPosition ?? 1) - 1))
                  .clamp(0, past.length);
          }
        }
        for (var i = first; i < end; i++) {
          if (selected.add(messages[i])) sequence.add(messages[i]);
        }
        continue;
      }
      final role = switch (item.role) {
        PromptRole.assistant => 'model',
        PromptRole.user => 'user',
        _ => 'system',
      };
      var raw = item.content;
      if (st && meta['forbid_overrides'] != true) {
        final override = switch (id) {
          'main' when original['prefer_character_prompt'] == true => textValue(
            fields['system_prompt'],
          ),
          'jailbreak' when original['prefer_character_jailbreak'] == true =>
            textValue(fields['post_history_instructions']),
          _ => '',
        };
        if (override.isNotEmpty) raw = override.replaceAll('{{original}}', raw);
      }
      var text = render(raw, role);
      if (text.trim().isEmpty) continue;
      if (!st && role == 'user') text = RisuSystemMessage.normalize(text);
      if (st && intValue(meta['injection_position']) == 1) {
        inject(text, {...meta, 'role': role});
        continue;
      }
      if (st && id == 'dialogueExamples' && raw == '{{mesExamples}}') {
        sequence.addAll(_examples(text, character.name, name));
        continue;
      }
      sequence.add(_Turn(role, text));
    }

    // A disabled chat slot suppresses history, never the user's new input.
    if (!hasHistory || (st && !sequence.contains(latest))) sequence.add(latest);
    if (agentContext != null &&
        agentContext.isNotEmpty &&
        !active.any((i) => i.content.contains('{{agent_context}}'))) {
      sequence.insert(0, _Turn('system', agentContext));
    }
    final leading =
        sequence.takeWhile((t) => t.role == 'system' && !t.history).toList();
    sequence.removeRange(0, leading.length);
    final system = leading.map((t) => t.text).join('\n\n');
    final limit = settings?.maxInputTokens;
    int cost(String text) =>
        TokenCounter.estimateTokenCount(text, tokenizer: tokenizer);
    if (limit != null && limit > 0) {
      var remaining = limit - cost(system);
      for (final injection in injections) {
        remaining -= cost(injection.turn.text);
      }
      for (final t in sequence) {
        if (!t.history) remaining -= cost(t.text);
      }
      final drop = <_Turn>{};
      for (final t in sequence.reversed) {
        if (!t.history) continue;
        remaining -= cost(t.text);
        if (remaining < 0) drop.add(t);
      }
      sequence.removeWhere(drop.contains);
    }
    final anchors = <int>[
      for (var i = 0; i < sequence.length; i++)
        if (sequence[i].history || sequence[i] == latest) i,
    ];
    if (anchors.isNotEmpty) {
      // Use the original indices so earlier insertions never shift depths.
      injections.sort((a, b) {
        if (a.depth != b.depth) return a.depth.compareTo(b.depth);
        if (a.order != b.order) return a.order.compareTo(b.order);
        return b.index.compareTo(a.index);
      });
      for (final injection in injections) {
        final d = injection.depth.clamp(0, anchors.length);
        final at = d == 0 ? anchors.last + 1 : anchors[anchors.length - d];
        sequence.insert(at, injection.turn);
      }
    }
    return ExternalPrompt._(system, sequence);
  }

  static List<_Turn> _examples(String text, String character, String user) {
    final turns = <_Turn>[];
    var role = 'system';
    final body = StringBuffer();
    void flush() {
      final value = body.toString().trim();
      if (value.isNotEmpty) turns.add(_Turn(role, value));
      body.clear();
    }

    for (final line in text.split('\n')) {
      if (line.trim().toUpperCase() == '<START>') {
        flush();
        role = 'system';
        continue;
      }
      if (line.startsWith('$character:') || line.startsWith('$user:')) {
        flush();
        role = line.startsWith('$character:') ? 'model' : 'user';
        body.writeln(line.substring(line.indexOf(':') + 1).trimLeft());
      } else {
        body.writeln(line);
      }
    }
    flush();
    return turns;
  }
}

class _Turn {
  final String role, text, speaker;
  final bool history;
  _Turn(this.role, this.text, {this.history = false, this.speaker = ''});
}

class _Injection {
  final _Turn turn;
  final int depth, order, index;
  _Injection(this.turn, this.depth, this.order, this.index);
}
