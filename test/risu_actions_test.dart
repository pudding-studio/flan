import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/utils/cbs/cbs_context.dart';
import 'package:flan/utils/character_card_parser.dart';
import 'package:flan/utils/risu_display.dart';
import 'package:flan/utils/risu_markup.dart';
import 'package:flan/utils/risu_media.dart';
import 'package:flan/utils/risu_script.dart';
import 'package:flan/widgets/common/markdown_text.dart';
import 'package:flan/widgets/common/risu_media_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _page(String text, RisuAssets card, {bool reduced = false}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: SizedBox(
            width: 250,
            child: SingleChildScrollView(
              child: MarkdownText(
                text: card.format(text, showImages: true),
                assets: card,
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  test(
    'inline and named controls are registered from the imported greeting only',
    () {
      RisuDisplay parse(String greeting) {
        final card = CharacterCardParser.parseCharacterCard({
          'spec': 'chara_card_v3',
          'data': {'first_mes': greeting},
        });
        expect(card.risuDisplay, isNotNull);
        return RisuDisplay.parse(card.risuDisplay);
      }

      final first = parse('''<button onclick="setVar('a',1)">Run</button>''');
      expect(first.script.run("setVar('a',1)", {}, inline: true), {'a': '1'});
      final declared = parse(
        '''<script>function greet(){setVar("a",2);}</script>
      <button onclick="greet()">Hello</button>''',
      );
      expect(declared.script.run('greet', {}), {'a': '2'});
      final assets = RisuAssets({}, onAction: (_, _) {});
      expect(
        assets.format(
          '''<button style="display:none" onclick="greet()">Hidden</button>
      <script>function other(){setVar("a",0);}</script>''',
          showImages: true,
        ).trim(),
        isEmpty,
      );
      expect(declared.script.contains('other'), isFalse);
    },
  );
  testWidgets('icon-only actions use accessible labels and hide command text', (
    tester,
  ) async {
    final calls = <String>[];
    final assets = RisuAssets(
      {},
      onAction: (action, inline) => calls.add(action),
    );
    const body = """<button risu-trigger="CloseAllPanels"></button>
      <button aria-label="Select" onclick="setVar('a',1)"></button>
      <button onclick="doSomething()"></button>""";
    await tester.pumpWidget(_page(body, assets));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('doSomething', findRichText: true),
      findsNothing,
    );
    await tester.tap(find.byIcon(Icons.close));
    await tester.tap(find.text('Select'));
    expect(calls, ['CloseAllPanels', "setVar('a',1)"]);
  });
  test('conditional CBS anchor appends the controls to the latest message', () {
    final card = RisuDisplay.parse(
      RisuDisplay.encode({
        'customScripts': [
          {
            'type': 'editdisplay',
            'flag': '<cbs>',
            'in':
                r'{{#if {{equal::{{chat_index}}::{{lastmessageid}}}}}}${{/if}}',
            'out': '{{button::Menu::open}}',
          },
        ],
      }),
    );
    final context = CbsContext(
      messages: List.filled(2, const CbsMessage(role: 'char', data: 'A')),
    );
    expect(card.apply('A', context, index: 0), 'A');
    expect(card.apply('A', context, index: 1), contains('risu-trigger="open"'));
  });

  test(
    'Lua helpers, JS arrows and unsupported calls respect the action boundary',
    () {
      final script = RisuScript(
        {'mode': '1'},
        [
          {
            'type': 'triggerlua',
            'code': '''
        local function inc(a) return a+1 end
        function step(id)
          local n = tonumber(getChatVar(id,'mode'))
          if n == 1 then
            setChatVar(id,'mode', tostring(inc(n)))
          elseif n == 2 then setChatVar(id,'mode', '3')
          else setChatVar(id,'mode', '0') end
        end
        function again(id) again(id) end
      ''',
          },
          {
            'type': 'triggercode',
            'code': '''
        const js = (id) => {
          let v=Number(getChatVar(id,"mode"));
          v += 2;
          if (v >= 3 && true) setVar("choice", v == 3 ? "yes" : "no");
        };
      ''',
          },
        ],
      );
      final v = script.run('step', {})!;
      expect(v, {'mode': '2'});
      expect(script.run('step', v), {'mode': '3'});
      expect(script.run('js', {}), {'choice': 'yes'});
      expect(script.run('again', v), isNull);
      for (final command in [
        'fetch("https://example.invalid")',
        'document.getElementById("x").innerHTML="html"',
        'setChat(0,1,"changed")',
        'setVar("k","{{getvar::secret}}")',
        'while(true){}',
        'unknown(',
        'setVar("n",1);' * 40,
      ]) {
        expect(
          script.run('setVar("mode","0");$command', v, inline: true),
          isNull,
          reason: command,
        );
        expect(v, {'mode': '2'});
      }
    },
  );
  testWidgets(
    'card buttons toggle CSS classes and update panel text without executing script tags',
    (tester) async {
      final card = RisuDisplay.parse(
        RisuDisplay.encode({
          'backgroundHTML': '''
        <style>.panel{display:none}.panel.visible{display:block}</style>
        <script>function show(){
          document.getElementById("view").classList.toggle("visible");
          document.getElementById("label").textContent="Ready";
        }</script>
      ''',
        }),
      );
      Map<String, String> vars = {};
      final assets = RisuAssets(
        {},
        onAction: (name, inline) {
          vars = card.script.run(name, vars, inline: inline)!;
        },
      );
      final body = card.apply('''{{button::Open::show}}
      <div class="panel" id="view"><span id="label">Hidden</span>
      <button onclick="show()">Close</button></div>
      <script>show()</script>''', CbsContext());
      Future<void> redraw() async {
        assets.updatePanel(vars, card.styles);
        await tester.pumpWidget(_page(body, assets));
        await tester.pumpAndSettle();
      }

      await redraw();
      expect(find.text('Close'), findsNothing);
      expect(vars, isEmpty);
      await tester.tap(find.text('Open'));
      await redraw();
      expect(find.textContaining('Ready', findRichText: true), findsWidgets);
      await tester.tap(find.text('Close'));
      await redraw();
      expect(find.text('Close'), findsNothing);
      expect(
        RisuAssets.plainText(assets.format(body, showImages: true)),
        isNot(contains('Ready')),
      );
    },
  );
  testWidgets('local media are lazy and macros inside attributes stay intact', (
    tester,
  ) async {
    var reads = 0;
    final assets = RisuAssets(
      {},
      media: [
        for (final video in [false, true])
          RisuMedia(
            video ? 'Clip.mp4' : 'Song.wav',
            video: video,
            read: () async {
              reads++;
              return null;
            },
          ),
      ],
    );
    const source = '''<audio autoplay src="{{audio::song}}"></audio>
      <video><source src="{{video::clip}}"></video>
      <video src="https://example.invalid/clip"></video>
      <audio src="file:///song.wav"></audio>''';
    final safe = assets.format(source, showImages: true);
    expect(safe, contains('<video src="Clip.mp4"></video>'));
    expect(safe, contains('<audio src="Song.wav"></audio>'));
    expect(safe, isNot(contains('autoplay')));
    expect(safe, isNot(contains('://')));
    expect(
      assets.format(
        '{{asset::clip}}{{sound::Song}}{{bgm::song.wav}}',
        showImages: false,
      ),
      '<audio src="Song.wav"></audio><audio src="Song.wav"></audio>',
    );
    await tester.pumpWidget(_page(source, assets));
    await tester.pumpAndSettle();
    expect(find.byType(RisuMediaPlayer), findsNWidgets(2));
    expect(reads, 0);
    await tester.tap(find.byType(IconButton).first);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('responsive gradient panel animates and honors reduced motion', (
    tester,
  ) async {
    final assets = RisuAssets(
      {},
      styles: '''
      @keyframes appear{from{opacity:0;transform:translateY(8px)}to{opacity:1}}
      .tile{display:grid;grid-template-columns:repeat(4,1fr);gap:4px;
        animation:appear 1s infinite alternate;box-shadow:0 2px 4px #111;
        background:linear-gradient(90deg,#246,#abc)}
    ''',
    );
    const body = '<div class="tile"><div>A</div><div>B</div><div>C</div></div>';
    await tester.pumpWidget(_page(body, assets));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Wrap), findsWidgets);
    expect(
      tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .any(
            (w) =>
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).gradient is LinearGradient,
          ),
      isTrue,
    );
    expect(
      tester
          .widgetList<Opacity>(find.byType(Opacity))
          .any((w) => w.opacity > 0 && w.opacity < 1),
      isTrue,
    );
    await tester.pumpWidget(_page(body, assets, reduced: true));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(tester.takeException(), isNull);
  });
}
