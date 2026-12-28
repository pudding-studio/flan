import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parseFragment;
import 'risu_effects.dart';
import 'risu_media.dart';

/// Local asset references are resolved against the current card only.
/// No paths, HTML provided URLs or image data are copied into chat history.
class RisuAssets {
  final Map<String, String> images;
  final Map<String, String> emotions;
  final Map<String, String> _folded = {};
  Map<String, String> _css;
  Map<String, String> _frames;
  final _media = <String, RisuMedia>{};
  Map<String, String> _vars = const {};
  final void Function(String, bool)? onAction;

  void updatePanel(Map<String, String> vars, String styles) {
    _vars = vars;
    _css = _classes(styles);
    _frames = RisuEffects.keyframes(styles);
  }

  final bool localOnly;
  final Map<String, Future<Uint8List?> Function()> deferred;
  final _cache = <String, Future<Uint8List?>>{};
  static const databasePrefix = 'flan-asset:';

  /// Never accept an arbitrary image ID from the message. Only references
  /// registered when this room opened may read the database.
  Future<Uint8List?>? loadBytes(String source) {
    final load = deferred[source];
    if (load == null) return null;
    final future = _cache.remove(source) ?? load();
    _cache[source] = future;
    if (_cache.length > 12) _cache.remove(_cache.keys.first);
    return future;
  }

  RisuAssets(
    this.images, {
    this.emotions = const {},
    String styles = '',
    this.localOnly = false,
    this.deferred = const {},
    this.onAction,
    Iterable<RisuMedia> media = const [],
  }) : _css = _classes(styles),
       _frames = RisuEffects.keyframes(styles) {
    for (final item in media) {
      final name = item.name.trim().toLowerCase();
      _media[name] = item;
      _media.putIfAbsent(name.replaceFirst(_mediaExt, ''), () => item);
    }
    for (final entry in images.entries) {
      final key = entry.key.trim().toLowerCase();
      _folded.putIfAbsent(key, () => entry.value);
      _folded.putIfAbsent(key.replaceFirst(_ext, ''), () => entry.value);
    }
  }

  static final _mediaExt = RegExp(
    r'\.(mp3|aac|m4a|ogg|wav|flac|mp4|webm|mov)$',
  );
  static final _mediaToken = RegExp(
    r'\{\{(audio|sound|bgm|video|asset)::([^{}\n]+)\}\}',
    caseSensitive: false,
  );
  RisuMedia? media(String key) {
    final name = (_asset.firstMatch(key)?[2] ?? key).trim().toLowerCase();
    return _media[name] ?? _media[name.replaceFirst(_mediaExt, '')];
  }

  static final _ext = RegExp(
    r'\.(?:png|jpe?g|gif|webp|bmp|heic|avif)$',
    caseSensitive: false,
  );
  static final _asset = RegExp(
    r'\{\{(img|image|raw|path|source|asset|emotion|bg|audio|sound|video|bgm)::([^{}\n]+)\}\}',
    caseSensitive: false,
  );
  static final _legacy = RegExp(
    r'''<\s*(img|emotion)\s*=\s*["'“]([^"'”<>]+)["'”]\s*/?>''',
    caseSensitive: false,
  );
  static final markdownImage = RegExp(
    r'!\[([^\]\n]*)\]\(((?:[^()\n]|\([^()\n]*\))+)\)',
  );
  static final _inline = RegExp(
    r'\{\{(?:img|image|raw|path|source|asset|emotion|bg|audio|sound|video|bgm)::[^{}\n]+\}\}'
    r'|\*\*([^*\n]+)\*\*|\*([^*\n]+)\*|~~([^~\n]+)~~|\x60([^\x60\n]+)\x60|\n',
    caseSensitive: false,
  );
  static final _tags = RegExp(
    r'<(?:div|span|body|html|table|img|details|summary|style|p|br|hr|b|em|i|strong|small|s|u|h[1-6]|ul|ol|li|a|blockquote|pre|code|font|section|article|center|figure|script|iframe|link|object|video|audio|svg|form|button)(?:\s|/?>)',
    caseSensitive: false,
  );
  static bool isLocal(String source) =>
      source.startsWith(databasePrefix) ||
      source.startsWith('data:image/') ||
      (source.startsWith('/') && !source.startsWith('//')) ||
      source.startsWith('file:///') ||
      RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(source);

  static bool hasHtml(String text) => _tags.hasMatch(text);

  String? lookup(String name) {
    final raw = name.trim();
    final macro = _asset.firstMatch(raw);
    if (macro?.group(1)?.toLowerCase() == 'emotion') {
      return emotions[macro![2]!.trim().toLowerCase()];
    }
    final key = (macro?[2] ?? raw).trim();
    final lower = key.toLowerCase();
    return images[key] ??
        _folded[lower] ??
        _folded[lower.replaceFirst(_ext, '')];
  }

  /// Keep Markdown for ordinary messages. HTML image tags carry only the
  /// logical asset name until the widget is built, including on the web.
  String format(String text, {required bool showImages, String? emotion}) {
    final html =
        hasHtml(text) ||
        _mediaToken
            .allMatches(text)
            .any((m) => m[1]!.toLowerCase() != 'asset' || media(m[2]!) != null);
    String image(String name) {
      if (!showImages) return '';
      final source = lookup(name);
      if (source == null || (localOnly && !isLocal(source))) return '';
      final label = _asset.firstMatch(name)?[2] ?? name;
      if (html) return '<img src="${const HtmlEscape().convert(name)}">';
      return '![${label.replaceAll(']', '')}]($source)';
    }

    text = text.replaceAllMapped(
      _legacy,
      (m) =>
          '{{${m[1]!.toLowerCase() == 'emotion' ? 'emotion' : 'img'}::${m[2]!}}}',
    );
    if (emotion != null &&
        showImages &&
        emotions.containsKey(emotion.trim().toLowerCase())) {
      text = '{{emotion::$emotion}}\n\n$text';
    }
    if (!html) {
      text = text.replaceAllMapped(markdownImage, (m) {
        if (!showImages) return '';
        final ref = m[2]!;
        return localOnly || _asset.hasMatch(ref) || lookup(ref) != null
            ? image(ref)
            : m[0]!;
      });
      return text.replaceAllMapped(_asset, (m) => image(m[0]!));
    }
    // Turn standalone CBS macros into elements, without touching attributes.
    text = text.replaceAllMapped(markdownImage, (m) => image(m[2]!));
    final root = parseFragment(text);
    final localCss = root
        .querySelectorAll('style')
        .map((style) => style.text)
        .join('\n');
    final embedded = _classes(localCss);
    final frames = {..._frames, ...RisuEffects.keyframes(localCss)};
    void visit(Node parent, int depth, {bool literal = false}) {
      for (final node in parent.nodes.toList()) {
        if (node is Text) {
          if (literal || node.data.trim().isEmpty) continue;
          // Preserve ordinary chat formatting alongside generated panels.
          final matches = (depth == 0 ? _inline : _asset).allMatches(node.data);
          int cursor = 0;
          for (final match in matches) {
            if (match.start > cursor) {
              parent.insertBefore(
                Text(node.data.substring(cursor, match.start)),
                node,
              );
            }
            final value = match[0]!;
            if (value.startsWith('{{')) {
              final item = _mediaToken.hasMatch(value) ? media(value) : null;
              final ref = lookup(value);
              if (item != null) {
                if (showImages || !item.video) {
                  parent.insertBefore(
                    Element.tag(item.video ? 'video' : 'audio')
                      ..attributes['src'] = item.name,
                    node,
                  );
                }
              } else if (showImages && ref != null && isLocal(ref)) {
                parent.insertBefore(
                  Element.tag('img')..attributes['src'] = value,
                  node,
                );
              }
            } else if (value == '\n') {
              parent.insertBefore(Element.tag('br'), node);
            } else {
              const tags = ['strong', 'em', 's', 'code'];
              for (var i = 0; i < tags.length; i++) {
                if (match[i + 1] == null) continue;
                parent.insertBefore(
                  Element.tag(tags[i])..text = match[i + 1]!,
                  node,
                );
                break;
              }
            }
            cursor = match.end;
          }
          if (cursor != 0) node.data = node.data.substring(cursor);
          continue;
        }
        if (node is! Element ||
            depth > 36 ||
            _blocked.contains(node.localName)) {
          node.remove();
          continue;
        }
        final attrs = node.attributes;
        final id = node.id;
        if (id.isNotEmpty && _vars.isNotEmpty) {
          final label = _vars['@textContent:$id'];
          if (label != null) node.text = label;
          for (final e in _vars.entries) {
            final prefix = '@class:$id:';
            if (!e.key.startsWith(prefix)) continue;
            final name = e.key.substring(prefix.length);
            if (RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(name)) {
              if (e.value == '1') {
                node.classes.add(name);
              } else {
                node.classes.remove(name);
              }
            }
          }
        }
        final effects = <String, String>{};
        final style = _inlineStyle(
          [
            for (final c in node.classes.take(24)) ...[
              if (_css.containsKey(c)) _css[c]!,
              if (embedded.containsKey(c)) embedded[c]!,
              for (final modifier in node.classes.take(12)) ...[
                if (_css.containsKey('$c.$modifier')) _css['$c.$modifier']!,
                if (embedded.containsKey('$c.$modifier'))
                  embedded['$c.$modifier']!,
              ],
            ],
            if (id.isNotEmpty) ...[_css['#$id'] ?? '', embedded['#$id'] ?? ''],
            attrs['style'] ?? '',
            if (_vars.containsKey('@style:$id'))
              'display:${_vars['@style:$id']}',
          ].join(';'),
          effects,
          frames,
        );
        if (style.contains('display:none') ||
            style.contains('visibility:hidden') ||
            (style.contains('position:fixed') &&
                RegExp(r'(right|left):-').hasMatch(style))) {
          node.remove();
          continue;
        }
        if (node.localName == 'audio' || node.localName == 'video') {
          final ref = media(
            attrs['src'] ??
                node.querySelector('source')?.attributes['src'] ??
                '',
          );
          if (ref == null ||
              ref.video && !showImages ||
              ref.video != (node.localName == 'video')) {
            node.remove();
          } else {
            node.nodes.clear();
            attrs
              ..clear()
              ..['src'] = ref.name;
          }
          continue;
        }
        if (node.localName == 'button') {
          final action =
              attrs['risu-trigger'] ?? attrs['risu-btn'] ?? attrs['onclick'];
          final inline =
              attrs.containsKey('onclick') &&
              !attrs.containsKey('risu-trigger') &&
              !attrs.containsKey('risu-btn');
          final label = node.text.trim();
          final title =
              attrs['aria-label'] ??
              attrs['title'] ??
              node.querySelector('img')?.attributes['alt'] ??
              node.parent?.attributes['title'];
          if (onAction == null ||
              action == null ||
              action.isEmpty ||
              action.length > 512) {
            node.remove();
          } else {
            attrs.clear();
            attrs[inline ? 'data-click' : 'data-action'] = action;
            node.text = label.isNotEmpty ? label : title ?? '';
          }
          continue;
        }
        if (node.localName == 'img') {
          final name = attrs['src'] ?? '';
          final source = lookup(name);
          if (!showImages || source == null || !isLocal(source)) {
            node.remove();
          } else {
            attrs
              ..clear()
              ..['src'] = name;
          }
          continue;
        }
        if (attrs['title'] case final title?) {
          for (final child in node.children.where(
            (e) => e.localName == 'button',
          )) {
            child.attributes.putIfAbsent('title', () => title);
          }
        }
        final open = node.localName == 'details' && attrs.containsKey('open');
        attrs.clear();
        attrs.addAll(effects);
        if (open) attrs['open'] = '';
        if (style.isNotEmpty) attrs['style'] = style;
        visit(
          node,
          depth + 1,
          literal:
              literal || node.localName == 'pre' || node.localName == 'code',
        );
      }
    }

    visit(root, 0);
    return root.outerHtml;
  }

  static const _blocked = {
    'script',
    'style',
    'iframe',
    'object',
    'embed',
    'template',
    'source',
    'svg',
    'math',
    'canvas',
    'link',
    'meta',
    'base',
    'input',
    'form',
  };

  static final _selector = RegExp(
    r'([.#][a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?)\s*\{([^{}]*)\}',
  );
  static Map<String, String> _classes(String css) {
    if (css.isEmpty) return const {};
    // Later size overrides for the same class must retain its base colors.
    final groups = <String, StringBuffer>{};
    final clean = css
        .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
        .replaceAllMapped(
          RegExp(r'''\[class\*=["']([\w-]+)["']\]'''),
          (m) => '.${m[1]}',
        );
    for (final match in _selector.allMatches(clean)) {
      final key = match[1]!;
      groups.putIfAbsent(
          key.startsWith('.') ? key.substring(1) : key,
          StringBuffer.new,
        )
        ..write(match[2])
        ..write(';');
    }
    return groups.map((key, value) => MapEntry(key, value.toString()));
  }

  static final _prop = RegExp(
    r'^(display|visibility|flex-direction|justify-content|align-items|gap|position|right|left|color|background(-color)?|font-(size|weight|style)|text-(align|decoration)|border(-[a-z-]+)?|padding(-[a-z]+)?|margin(-[a-z]+)?|line-height|white-space|vertical-align)$',
  );
  static final _value = RegExp(r'^(?:[#a-zA-Z0-9. %,-]+|rgba?\([0-9. %,]+\))$');
  static final _colorStop = RegExp(r'#[0-9a-fA-F]{3,8}\b|rgba?\([0-9. %,]+\)');

  static String _inlineStyle(
    String css,
    Map<String, String> effects,
    Map<String, String> frames,
  ) {
    final result = <String, String>{};
    for (final part in css.split(';')) {
      final colon = part.indexOf(':');
      if (colon < 0) continue;
      var name = part.substring(0, colon).trim().toLowerCase();
      var value = part.substring(colon + 1).replaceAll('!important', '').trim();
      RisuEffects.parse(name, value, effects, frames);
      if (name == 'display' && value == 'grid') {
        effects.putIfAbsent('data-cols', () => '2');
        value = 'flex';
      }
      // Keep a fallback solid color when a gradient cannot be drawn.
      if ((name == 'background' || name == 'background-image') &&
          value.startsWith('linear-gradient(')) {
        final stop = _colorStop.firstMatch(value);
        if (stop == null) continue;
        name = 'background-color';
        value = stop[0]!;
      }
      if (value.length > 96 ||
          !_prop.hasMatch(name) ||
          !_value.hasMatch(value)) {
        continue;
      }
      if (RegExp(r'\d{4,}|-\d').hasMatch(value) &&
          !value.startsWith('#') &&
          name != 'right' &&
          name != 'left') {
        continue;
      }
      result[name] = value;
    }
    return result.entries.map((e) => '${e.key}:${e.value}').join(';');
  }

  static String plainText(String text) {
    if (!hasHtml(text)) return text.replaceAll(markdownImage, '');
    final root = parseFragment(text);
    for (final br in root.querySelectorAll('br')) {
      br.replaceWith(Text('\n'));
    }
    return root.nodes.map((node) => node.text ?? '').join();
  }
}
