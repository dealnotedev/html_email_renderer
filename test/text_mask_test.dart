import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/paint/text_mask.dart';
import 'package:html_email_renderer/src/rendering/layout/block_overflow_scroll.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/painted_ink.dart';

// The second text layout behind `background-clip: text`: made once, kept
// while the text stays as it is, and only for text that needs it.

const _clipped =
    'background:linear-gradient(90deg,#f00,#00f);'
    '-webkit-background-clip:text;color:transparent';

const _red =
    'background:linear-gradient(#f00,#f00);-webkit-background-clip:text;'
    'color:transparent';

Widget _host(
  String html, {
  double width = 300,
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

Future<Rect?> _redInk(WidgetTester tester) async =>
    (await paintedInk(tester, [const Color(0xffff0000)])).single;

void main() {
  setUp(() => CssTextMask.debugLayoutCount = 0);

  testWidgets('repainting keeps the layout; a new width makes a new one', (
    tester,
  ) async {
    const html =
        '<h1 style="$_clipped">Big sale</h1>'
        '<p>Only <span style="$_clipped">today</span></p>';
    await tester.pumpWidget(_host(html));
    expect(CssTextMask.debugLayoutCount, 2);
    for (var i = 0; i < 3; i++) {
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        paragraph.markNeedsPaint();
      }
      await tester.pump();
    }
    expect(CssTextMask.debugLayoutCount, 2);
    await tester.pumpWidget(_host(html, width: 200));
    expect(CssTextMask.debugLayoutCount, 4);
    // A font that arrives later changes the glyphs.
    await tester.binding.handleSystemMessage({'type': 'fontsChange'});
    await tester.pump();
    expect(CssTextMask.debugLayoutCount, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the inline boxes of a paragraph share one layout', (
    tester,
  ) async {
    // One each made a paragraph of many gradient links take quadratic time.
    final links = [
      for (var i = 0; i < 40; i++)
        'word <a href="https://example.com/$i" style="$_clipped">link $i</a>',
    ];
    await tester.pumpWidget(_host('<p>${links.join(' ')}</p>'));
    expect(CssTextMask.debugLayoutCount, 1);
  });

  testWidgets('follows text that scrolls inside a translucent element', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        '<div style="$_red"><div style="opacity:.9"><table width="900"><tr>'
        '<td style="color:#00f">XXXXXX</td><td>XXXX</td>'
        '<td style="color:#00f">${'X' * 50}</td></tr></table></div></div>',
        config: const HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.scrollableBlocks,
        ),
      ),
    );
    final before = (await _redInk(tester))!;
    await tester.drag(
      find.byType(HtmlBlockScroller).first,
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    final after = (await _redInk(tester))!;
    expect(after.left, lessThan(before.left - 20));
    expect(after.width, moreOrLessEquals(before.width, epsilon: 1));
  });

  testWidgets('a widget without a dry layout keeps its place in the text', (
    tester,
  ) async {
    final config = HtmlRenderConfig(
      blockedImageInfoBuilder: (context, info) => LayoutBuilder(
        builder: (context, constraints) =>
            const SizedBox(width: 60, height: 24),
      ),
    );
    Future<Rect?> ink(String css) async {
      await tester.pumpWidget(
        _host(
          '<h1 style="$css"><img src="https://example.com/a.png"> XX</h1>',
          config: config,
        ),
      );
      return _redInk(tester);
    }

    final plain = (await ink('color:#f00'))!;
    final clipped = (await ink(_red))!;
    expect(clipped.topLeft, offsetMoreOrLessEquals(plain.topLeft, epsilon: 1));
    expect(
      clipped.bottomRight,
      offsetMoreOrLessEquals(plain.bottomRight, epsilon: 1),
    );
  });

  testWidgets('text that hides its background is not laid out again', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        '<h1 style="$_clipped;color:#333">Opaque</h1>'
        '<h1 style="$_clipped"><span style="color:#333">Opaque</span></h1>'
        '<h1 style="background:linear-gradient(#f00,#00f)">Box</h1>'
        '<p style="color:transparent">Hidden</p>',
      ),
    );
    expect(CssTextMask.debugLayoutCount, 0);
  });

  testWidgets('the spans of a paragraph share one layout', (tester) async {
    await tester.pumpWidget(
      _host(
        '<p>${[for (var i = 0; i < 40; i++) '<b style="$_clipped">Gift $i</b> for you'].join(' ')}</p>',
      ),
    );
    expect(CssTextMask.debugLayoutCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a box that is not drawn is not in the mask', (tester) async {
    await tester.pumpWidget(
      _host(
        '<div style="$_clipped"><div style="position:relative">Sale'
        '<div style="position:absolute;left:-90px;width:50px">'
        '<div style="overflow:hidden">Left out</div></div></div></div>',
      ),
    );
    expect(CssTextMask.debugLayoutCount, 1);
    expect(tester.takeException(), isNull);
  });
}
