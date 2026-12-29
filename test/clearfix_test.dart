// Clearfixes: the `::before` and `::after` rules that make a block as high
// as its floats without extra markup (`content:""; display:table;
// clear:both`). The generated box itself is empty and invisible.
//
// Every line is 20px tall and the test font draws every glyph 16px wide. The
// positions are those of Chrome 159 for the same blocks with 20px lines.

import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/css/css_parser.dart';
import 'package:html_email_renderer/src/css/css_selector.dart';
import 'package:html_email_renderer/src/css/css_stylesheet.dart';
import 'package:html_email_renderer/src/css/style_resolver.dart';
import 'package:material_ui/material_ui.dart';

import 'support/hosts.dart';

const _both = 'content:"";display:table;clear:both';

Future<void> _pump(
  WidgetTester tester,
  String css,
  String html, {
  double width = 400,
  bool scrollView = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1600);
  addTearDown(tester.view.reset);
  final page =
      '<style>$css</style>'
      '<div style="font-size:16px;line-height:20px">$html</div>';
  const config = HtmlRenderConfig(
    selection: HtmlSelectionConfig(enabled: false),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: scrollView
          ? HtmlEmailScrollView(html: page, config: config)
          : SingleChildScrollView(
              child: HtmlEmailView(html: page, config: config),
            ),
    ),
  );
  await settle(tester);
}

/// The top-left corner of the line that holds [word], from [word]'s left
/// edge.
Offset _at(WidgetTester tester, String word) {
  final rect = textRect(tester, word);
  return Offset(rect.left, rect.center.dy - 10);
}

String _float(int width, int height, {String side = 'left'}) =>
    '<div style="float:$side;width:${width}px;height:${height}px"></div>';

/// A block of class `cf` with a 100px wide, 50px high float and a line of
/// text, and the block after it.
final _row = '<div class="cf">${_float(100, 50)}Text</div><div>Next</div>';

void main() {
  group('a block with a clearfix holds its floats', () {
    for (final (name, css) in [
      ('::after with display:table', '.cf::after{$_both}'),
      (
        '::after with display:block',
        '.cf::after{content:"";display:block;clear:both}',
      ),
      ('one colon', '.cf:after{content:"";display:table;clear:both}'),
      ('upper case', '.cf:AFTER{CONTENT:"";DISPLAY:TABLE;CLEAR:BOTH}'),
      (
        'the visibility and height:0 variant',
        '.cf:after{visibility:hidden;display:block;font-size:0;content:".";'
            'clear:both;height:0}* html .cf{height:1%}.cf{*zoom:1;zoom:1}',
      ),
      (
        'the ::before and ::after pair',
        '.cf:before,.cf:after{content:" ";display:table}.cf:after{clear:both}'
            '.cf{zoom:1}',
      ),
      ('clear:left', '.cf::after{content:"";display:block;clear:left}'),
      (
        'a flow-root box',
        '.cf::after{content:"";display:flow-root;clear:both}',
      ),
      ('a class of its ancestor', 'div div.cf:first-child::after{$_both}'),
      (
        'a custom property',
        '.cf{--c:both}.cf::after{content:"";display:block;clear:var(--c)}',
      ),
      ('a cascade layer', '@layer a{.cf::after{$_both}}'),
    ]) {
      testWidgets(name, (tester) async {
        await _pump(tester, css, _row);
        expect(_at(tester, 'Text'), const Offset(100, 0));
        expect(_at(tester, 'Next'), const Offset(0, 50));
      });
    }

    testWidgets('in a scroll view', (tester) async {
      await _pump(tester, '.cf::after{$_both}', _row, scrollView: true);
      expect(_at(tester, 'Next'), const Offset(0, 50));
    });

    testWidgets('in a message prepared ahead', (tester) async {
      final prepared = (await tester.runAsync(
        () => prepareHtmlEmail(
          '<style>.cf::after{$_both}</style>'
          '<div style="font-size:16px;line-height:20px">$_row</div>',
        ),
      ))!;
      await tester.pumpWidget(
        MaterialApp(home: HtmlEmailScrollView.prepared(prepared: prepared)),
      );
      await settle(tester);
      expect(_at(tester, 'Next'), const Offset(0, 50));
    });

    testWidgets('and its background covers them', (tester) async {
      await _pump(
        tester,
        '.cf{background:#ffd;padding:10px}.cf:after{$_both}',
        '<div class="cf">${_float(80, 40)}<div style="float:right">Nav</div>'
            '</div><div>Next</div>',
      );
      final box = tester.renderObject<RenderBox>(
        find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              (widget.decoration as BoxDecoration).color ==
                  const Color(0xffffffdd),
        ),
      );
      expect(box.size, const Size(400, 60));
      expect(_at(tester, 'Nav'), const Offset(342, 10));
      expect(_at(tester, 'Next'), const Offset(0, 60));
    });

    testWidgets('of blocks inside it too', (tester) async {
      await _pump(
        tester,
        '.cf::after{$_both}',
        '<div class="cf"><div>${_float(100, 50)}Text</div></div>'
            '<div>Next</div>',
      );
      expect(_at(tester, 'Next'), const Offset(0, 50));
    });

    testWidgets('around a floated table alone', (tester) async {
      await _pump(
        tester,
        '.cf::after{$_both}',
        '<div class="cf"><table align="left" width="100" cellpadding="0" '
            'cellspacing="0"><tr><td>One<br>two</td></tr></table></div>'
            '<div>Next</div>',
      );
      expect(_at(tester, 'Next'), const Offset(0, 40));
    });

    testWidgets('in a list', (tester) async {
      await _pump(
        tester,
        '.cf::after{$_both}ul{margin:0;padding:0;list-style:none}'
            'li{float:left;margin-right:16px}',
        '<ul class="cf"><li>Home</li><li>News</li></ul><div>Next</div>',
      );
      expect(_at(tester, 'News'), const Offset(80, 0));
      expect(_at(tester, 'Next'), const Offset(0, 20));
    });
  });

  testWidgets('a rule in a media query clears where the query applies', (
    tester,
  ) async {
    const css =
        '@media (max-width:480px){.cf::after{content:"";display:table;'
        'clear:both}}';
    for (final (width, next) in [
      (400.0, const Offset(0, 50)),
      (600.0, const Offset(100, 20)),
      (400.0, const Offset(0, 50)),
    ]) {
      await _pump(tester, css, _row, width: width);
      expect(_at(tester, 'Next'), next, reason: 'width $width');
    }
  });

  group('the box a clearfix makes', () {
    testWidgets('clears the floats of its side only', (tester) async {
      await _pump(
        tester,
        '.cf::after{content:"";display:block;clear:left}',
        '<div class="cf">${_float(100, 40)}${_float(100, 80, side: 'right')}'
            'Text</div><div>Next</div>',
      );
      expect(_at(tester, 'Next'), const Offset(0, 40));
    });

    testWidgets('clears the floats beside the block as well', (tester) async {
      await _pump(
        tester,
        '.cf::after{$_both}',
        '${_float(90, 120)}<div class="cf">${_float(60, 40, side: 'right')}'
            'Text</div><div>Next</div>',
      );
      expect(_at(tester, 'Text'), const Offset(90, 0));
      expect(_at(tester, 'Next'), const Offset(0, 120));
    });

    testWidgets('at the start moves the content below them', (tester) async {
      await _pump(
        tester,
        '.cf::before{content:"";display:block;clear:both}',
        '${_float(90, 50)}<div class="cf">Text</div><div>Next</div>',
      );
      expect(_at(tester, 'Text'), const Offset(0, 50));
      expect(_at(tester, 'Next'), const Offset(0, 70));
    });

    testWidgets('keeps the margins of the content inside', (tester) async {
      // The last margin ends at 56, above the float's 70px; the pair of
      // tables holds the first one too.
      for (final (css, text, next) in [
        ('.cf::after{content:"";display:block;clear:both}', 16.0, 86.0),
        (
          '.cf:before,.cf:after{content:"";display:table}.cf:after{clear:both}',
          16.0,
          70.0,
        ),
      ]) {
        await _pump(
          tester,
          css,
          '<div class="cf">${_float(90, 70)}<p style="margin:16px 0">Text</p>'
          '</div><div>Next</div>',
        );
        expect(_at(tester, 'Text'), Offset(90, text), reason: css);
        expect(_at(tester, 'Next'), Offset(0, next), reason: css);
      }
    });
  });

  group('is not made by', () {
    for (final (name, css) in [
      ('a box without content', '.cf::after{display:block;clear:both}'),
      ('content:none', '.cf::after{content:none;display:block;clear:both}'),
      ('an inline box', '.cf::after{content:"";clear:both}'),
      (
        'an absolutely positioned box',
        '.cf::after{content:"";display:block;clear:both;position:absolute}',
      ),
      (
        'a floated box',
        '.cf::after{content:"";display:block;clear:both;float:left}',
      ),
      ('clear:none', '.cf::after{content:"";display:block;clear:none}'),
      ('a hovered block', '.cf:hover::after{$_both}'),
      ('another pseudo-element', '.cf::first-line{$_both}'),
      ('the block itself', '.other::after{$_both}'),
      (
        'a rule a more specific one overrides',
        'div.cf::after{clear:none}.cf::after{$_both}',
      ),
      (
        'an important override',
        '.cf::after{display:none!important}div.cf::after{$_both}',
      ),
    ]) {
      testWidgets(name, (tester) async {
        await _pump(tester, css, _row);
        expect(_at(tester, 'Next'), const Offset(100, 20));
      });
    }
  });

  group('the stylesheet', () {
    test('keeps the rules of generated boxes apart from its rules', () {
      final sheet = CssParser.parseStylesheet(
        'p{color:red}.cf::after{$_both}.cf:before{content:"";display:table}'
        'p::after{color:red}a:hover::after{$_both}q::after{content:"x"}',
      );
      expect(sheet.rules, hasLength(1));
      expect(sheet.generatedBoxes['after']!.rules, hasLength(2));
      expect(sheet.generatedBoxes['before']!.rules, hasLength(1));
    });

    test('keeps none when no generated box clears floats', () {
      final sheet = CssParser.parseStylesheet(
        '.icon::before{content:"x";display:block}.a::after{clear:none}'
        '*::after{all:unset}p{clear:both}',
      );
      expect(sheet.rules, hasLength(1));
      expect(sheet.generatedBoxes, isEmpty);
    });

    test('keeps at most the allowed number of them', () {
      final sheet = CssParser.parseStyleBlocks([
        (List.filled(50, '.cf::after{$_both}').join(), null),
      ], maxRules: 10);
      expect(sheet.rules, isEmpty);
      expect(sheet.generatedBoxes['after']!.rules, hasLength(10));
    });

    test('depends on the media conditions of these rules', () {
      final sheet = CssParser.parseStylesheet(
        '@media (max-width:480px){.cf::after{$_both}}',
      );
      expect(sheet.mediaQueries, hasLength(1));
      expect(sheet.mediaDependencies, CssMediaDependency.width);
    });

    test('gives them the specificity of the whole selector', () {
      final selector = CssSelector.tryParse('#a .b::after')!;
      expect(selector.neverMatches, isTrue);
      expect(selector.generatedBox, 'after');
      expect(selector.originating!.neverMatches, isFalse);
      expect(selector.originating!.specificity, (1, 1, 1));
      expect(CssSelector.tryParse('.b')!.originating, isNull);
      expect(CssSelector.tryParse('.b::marker')!.originating, isNull);
    });
  });

  test('matching generated boxes is charged to the selector budget', () {
    StyleResolver resolver(String css, int visits) => StyleResolver(
      stylesheet: CssParser.parseStylesheet(css),
      rootStyle: const HtmlStyle(fontSize: 16),
      availableWidth: 400,
      matchContext: CssMatchContext(maxVisits: visits),
    );
    final element = dom.Element.tag('div')..classes.add('cf');
    final rules = List.filled(20, '.cf::after{$_both}').join();

    final roomy = resolver(rules, 1000);
    expect(roomy.clearingBoxOf(element, before: false)?.clear, 'both');
    expect(roomy.clearingBoxOf(element, before: true), isNull);
    expect(roomy.matchLimitReached, isNull);

    final tight = resolver(rules, 10);
    expect(tight.clearingBoxOf(element, before: false), isNull);
    expect(tight.matchLimitReached, isNotNull);

    // A stylesheet without a clearfix is not matched for one.
    final plain = resolver('.cf::after{content:"x"}', 0);
    expect(plain.clearingBoxOf(element, before: false), isNull);
    expect(plain.matchLimitReached, isNull);
  });
}
