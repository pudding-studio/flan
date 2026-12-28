import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/utils/cbs/cbs_context.dart';
import 'package:flan/utils/chat_content_formatter.dart';
import 'package:flan/utils/prompt_builder.dart';
import 'package:flan/utils/risu_display.dart';
import 'package:flan/utils/risu_markup.dart';
import 'package:flan/widgets/common/markdown_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final assets = RisuAssets(
    {'Mira happy.webp': '/card/smile.webp', 'Park': '/card/park.jpeg'},
    emotions: {'happy': '/card/portrait.png'},
    localOnly: true,
  );
  final display = RisuDisplay.parse(
    RisuDisplay.encode({
      'defaultVariables': 'recent=1',
      'backgroundHTML':
          '<style>.panel { color: {accent}; padding: 5px; '
          'background:linear-gradient(130deg, #13151c 0%, #202330); }'
          '@media (max-width:640px) {.panel {padding:8px;}}</style>',
      'customScripts': [
        {'type': 'editinput', 'in': 'Mira', 'out': 'wrong'},
        {'type': 'editoutput', 'in': 'Mira', 'out': 'wrong'},
        {'type': 'editdisplay', 'in': '{accent}', 'out': '#455677'},
        {
          'type': 'editdisplay',
          'in': r'<img="(.*?) (happy|sad)">',
          'out':
              r'{{#if {{equal::{{getvar::recent}}::1}}}}'
              r'{{#if {{greater_equal::{{chat_index}}::{{? {{lastmessageid}}-1}}}}}}'
              r'<table class="panel"><tr><td><img src="{{raw::$1 $2}}"></td></tr></table>'
              r'{{/if}}{{/if}}',
          'ableFlag': true,
          'flag': 'gi<order 0>',
        },
      ],
    }),
  );
  final context = CbsContext(
    defaultChatVars: display.variables,
    messages: List.filled(3, const CbsMessage(role: 'char', data: 'reply')),
    assets: ['Mira happy', 'Park'],
  );

  test('asset list is available to the prompt, without disk paths', () {
    expect(
      PromptBuilder.replaceKeywords(
        '{{assetlist}}',
        const {},
        context: context,
      ),
      '["Mira happy","Park"]',
    );
  });

  test('resolves image aliases, plain, Markdown, and legacy tags', () {
    for (final ref in [
      'img',
      'image',
      'asset',
      'bg',
      'raw',
      'source',
      'path',
    ]) {
      expect(
        assets.format('{{$ref::mira HAPPY}}', showImages: true),
        '![mira HAPPY](/card/smile.webp)',
      );
    }
    expect(
      assets.format('<img="Park.png">', showImages: true),
      '![Park.png](/card/park.jpeg)',
    );
    expect(
      assets.format('![smile]({{raw::Mira happy}})', showImages: true),
      '![Mira happy](/card/smile.webp)',
    );
    expect(
      assets.format('<Emotion="Happy">', showImages: true),
      '![Happy](/card/portrait.png)',
    );
    expect(assets.format('Hello {{img::missing}}', showImages: true), 'Hello ');
    expect(
      assets.format('![foo](https://example.invalid/a)', showImages: true),
      isEmpty,
    );
    expect(
      assets.format('a <img="Park">b {{asset::Park}}c', showImages: false),
      'a b c',
    );
    expect(
      assets.format('**hello**\n\nthere', showImages: true),
      '**hello**\n\nthere',
    );
  });

  test(
    'nested display conditions and names resolve only in the visible reply',
    () {
      const source = '<img="Mira happy">';
      String show(int index, {bool images = true}) =>
          ChatContentFormatter.buildDisplayContent(
            content: source,
            chatRoom: ChatRoom(
              characterId: 1,
              name: 'test',
              showImages: images,
            ),
            regexRules: const [],
            display: display,
            context: context,
            index: index,
            assets: RisuAssets(assets.images, styles: display.styles),
          );
      expect(show(0), isEmpty);
      final rendered = show(2);
      expect(rendered, contains('<table'));
      expect(rendered, contains('color:#455677'));
      expect(rendered, contains('background-color:#13151c'));
      expect(rendered, contains('padding:8px'));
      expect(rendered, isNot(contains('padding:5px')));
      expect(rendered, contains('<img src="{{raw::Mira happy}}"'));
      expect(rendered, isNot(contains('/card/')));
      expect(rendered, isNot(contains('wrong')));
      expect(show(2, images: false), isNot(contains('<img')));
      expect(context.messages.last.data, 'reply');
      expect(context.chatVars, isEmpty);
    },
  );

  test(
    'broken expressions, code, writes, loops and unsupported rules do not run',
    () {
      final card = RisuDisplay.parse(
        RisuDisplay.encode({
          'customScripts': [
            for (final pattern in [
              '(',
              r'(a+)+$',
              r'(?=a)',
              r'a*a*a*a*b',
              r'(a)\1',
            ])
              {'type': 'editdisplay', 'in': pattern, 'out': 'bad'},
            {'type': 'editdisplay', 'in': 'aa', 'out': 'bad', 'disabled': true},
            {'type': 'editdisplay', 'in': 'aa', 'out': '{{button::no}}'},
          ],
        }),
      );
      expect(card.apply('aa', context), 'aa');
      expect(
        card.apply('{{#each [1,2] as x}}do{{/each}}', context),
        isNot(contains('dodo')),
      );
      expect(card.apply('{{history}}', context), isNot(contains('reply')));
      card.apply('{{setvar::recent::0}}', context);
      expect(context.chatVars, isEmpty);
      expect(RisuDisplay.parse('bad').apply('text', context), 'text');
    },
  );

  test('two digit captures, movement, and first-only flags', () {
    final card = RisuDisplay.parse(
      RisuDisplay.encode({
        'customScripts': [
          {
            'type': 'editdisplay',
            'in': r'(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)',
            'out': r'@@move_top <b>$10 $1 $& $$</b>',
          },
          {
            'type': 'editdisplay',
            'in': r'\bhi\b',
            'out': 'hello',
            'ableFlag': true,
            'flag': 'i',
          },
        ],
      }),
    );
    expect(
      card.apply('Hi hi abcdefghij', context),
      '<b>j a abcdefghij \$</b>\nhello hi ',
    );
  });

  test(
    'HTML ignores scripts, handlers, links, network and arbitrary local paths',
    () {
      final text = assets.format(
        '''
<style>@import url(https://example.invalid/font);.box {color:red;background:url(https://example.invalid/x)}</style>
<div class="box" onclick="call()" id="x">Card<br>text<a href="https://example.invalid">link</a>
<iframe src="file:///private"></iframe><script>bad()</script>
<img src="https://example.invalid"><img src="file:///private"><img src="data:image/png;base64,AA==">
<img src="{{raw::Park}}" onerror="bad()"><svg><image href="x"/></svg></div>''',
        showImages: true,
      );
      expect(text, contains('color:red'));
      expect(text, contains('<img src="{{raw::Park}}">'));
      for (final value in [
        'script',
        'iframe',
        'svg',
        'bad()',
        'onclick',
        'onerror',
        'example.invalid',
        'private',
        'href',
        'data:image',
        'url(',
      ]) {
        expect(text, isNot(contains(value)));
      }
      expect(RisuAssets.plainText(text), contains('Card\ntextlink'));
      expect(RisuAssets.plainText(text), isNot(contains('Park')));
      expect(
        assets.format('<div>{{img::Park}}</div>', showImages: false),
        '<div></div>',
      );
    },
  );

  test(
    'keeps prose and Markdown next to HTML and hides parenthesized paths from search',
    () {
      final card = RisuAssets({
        'View (day)': '/my card (1)/View (day).png',
      }, localOnly: true);
      final plain = card.format('{{img::View (day)}}\nHello', showImages: true);
      expect(RisuAssets.plainText(plain), '\nHello');
      final html = card.format(
        '**hello**\n*world* {{asset::View (day)}}\n<div>status</div>',
        showImages: true,
      );
      expect(html, contains('<strong>hello</strong><br><em>world</em>'));
      expect(html, contains('<img src="{{asset::View (day)}}">'));
      expect(RisuAssets.plainText(html), contains('hello\nworld'));
    },
  );

  testWidgets('database images load on display and only for this card', (
    tester,
  ) async {
    final bytes = img.encodePng(img.Image(width: 2, height: 2));
    int reads = 0;
    final card = RisuAssets(
      {'badge': 'flan-asset:7'},
      localOnly: true,
      deferred: {
        'flan-asset:7': () async {
          reads++;
          return bytes;
        },
      },
    );
    expect(card.loadBytes('flan-asset:9'), isNull);
    final text = card.format(
      '<img src="badge"><img src="badge"><img src="flan-asset:9">',
      showImages: true,
    );
    expect(reads, 0);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MarkdownText(text: text, assets: card),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.byType(Image), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('card tables and details show only embedded local images', (
    tester,
  ) async {
    final bytes = img.encodePng(img.Image(width: 2, height: 2));
    final card = RisuAssets({
      'badge': 'data:image/png;base64,${base64Encode(bytes)}',
      'remote': 'https://example.invalid/not-local.png',
    }, localOnly: true);
    final html = card.format(
      '''
<table><tr><td>Level 7</td><td><img src="{{raw::badge}}"></td></tr></table>
<details><summary>Inventory</summary><b>Crystal</b></details>
<img src="remote"><img src="https://example.invalid"><script>bad()</script>''',
      showImages: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MarkdownText(text: html, assets: card),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Level 7', findRichText: true), findsWidgets);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
    expect(find.textContaining('Crystal', findRichText: true), findsNothing);
    await tester.tap(
      find.textContaining('Inventory', findRichText: true).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Crystal', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
