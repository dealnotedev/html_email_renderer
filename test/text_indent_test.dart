import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/layout/inline_text_indent.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hosts.dart';
import 'support/painted_ink.dart';
import 'support/semantics.dart';
import 'support/test_fonts.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

/// [text] in red, to find where it is painted.
String _inRed(String text) => '<font color="#ff0000">$text</font>';

/// [text] in blue.
String _inBlue(String text) => '<font color="#0000ff">$text</font>';

/// Expects [text], the only text in [color], to be painted from [left] to
/// [right], and the text engine to report its box there.
Future<void> _expectPainted(
  WidgetTester tester,
  String text,
  Color color,
  double left,
  double right, {
  String? reason,
}) async {
  final ink = (await paintedInk(tester, [color])).single;
  expect(ink, isNotNull, reason: '$reason: "$text" is not painted');
  // A device pixel (a third of a logical one) of rounding.
  expect(ink!.left, closeTo(left, 0.34), reason: '$reason: left of "$text"');
  expect(ink.right, closeTo(right, 0.34), reason: '$reason: right of "$text"');
  final box = textRect(tester, text);
  expect(box.left, closeTo(left, 0.34), reason: '$reason: box of "$text"');
  expect(box.right, closeTo(right, 0.34), reason: '$reason: box of "$text"');
}

Future<void> _pump(WidgetTester tester, String html, {double width = 400}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html),
          ),
        ),
      ),
    );

/// The global left edge of [char] (its [nth] occurrence) in the paragraph
/// that contains it.
double _left(WidgetTester tester, String char, {int nth = 0}) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .firstWhere(
        (p) => p.text.toPlainText(includeSemanticsLabels: false).contains(char),
      );
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  var index = text.indexOf(char);
  for (var i = 0; i < nth; i++) {
    index = text.indexOf(char, index + 1);
  }
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first;
  return paragraph.localToGlobal(Offset(box.left, box.top)).dx;
}

void main() {
  group('a positive text-indent', () {
    testWidgets('indents the first line by a length', (tester) async {
      // Chrome: "a" at 30px, and at 28px for 2em of a 14px font.
      await _pump(tester, '<p style="text-indent:30px">abc</p>');
      expect(_left(tester, 'a'), 30);
      await _pump(tester, '<p style="text-indent:2em">abc</p>');
      expect(_left(tester, 'a'), 28);
    });

    testWidgets('a percentage is of the block width', (tester) async {
      // Chrome: 10% of the 400px block.
      await _pump(tester, '<p style="text-indent:10%">abc</p>');
      expect(_left(tester, 'a'), 40);
    });

    testWidgets('indents only the first line', (tester) async {
      // 100px: "aaaa" after the 30px indent fills the first line (86px);
      // the wrapped "bbbb" starts at the edge.
      await _pump(
        tester,
        '<p style="text-indent:30px">aaaa bbbb</p>',
        width: 100,
      );
      expect(_left(tester, 'a'), 30);
      expect(_left(tester, 'b'), 0);
    });

    testWidgets('not after a line break, unless each-line', (tester) async {
      await _pump(tester, '<p style="text-indent:30px">one<br>two</p>');
      expect(_left(tester, 'o'), 30);
      expect(_left(tester, 't'), 0);
      await _pump(
        tester,
        '<p style="text-indent:30px each-line">one<br>two</p>',
      );
      expect(_left(tester, 'o'), 30);
      expect(_left(tester, 't'), 30);
    });

    testWidgets('is inherited by child blocks, and text after a child block '
        'is not a first line', (tester) async {
      // Chrome: the inner div's first line is indented (text-indent is
      // inherited); the outer div's anonymous line after it is not.
      await _pump(
        tester,
        '<div style="text-indent:30px"><div>x</div>after</div>',
      );
      expect(_left(tester, 'x'), 30);
      expect(_left(tester, 'f'), 14);
    });
  });

  group('a negative text-indent', () {
    testWidgets('hangs the bullet of an Outlook list paragraph', (
      tester,
    ) async {
      // Word's list paragraph: margin-left 36pt (48px), text-indent -18pt
      // (-24px). Chrome draws the bullet at 24px and the wrapped lines at
      // 48px, under the item text rather than under the bullet.
      await _pump(
        tester,
        '<p class="MsoListParagraph" style="margin:0 0 0 36pt;'
        'text-indent:-18pt">*&nbsp;Item text that wraps onto a second '
        'line</p>',
        width: 300,
      );
      final indent = tester.renderObject<RenderTextIndent>(
        find.byType(TextIndent),
      );
      expect(indent.debugFirstLineShift, -24);
      expect(indent.debugOtherLinesInset, 0);
      // The paragraph lays out at the margin; its first line starts 24px
      // further left.
      expect(_left(tester, '*'), closeTo(24, 0.01));
      expect(_left(tester, 'w', nth: 0), greaterThanOrEqualTo(48));
    });

    testWidgets('in preserved white space that ends with a line break', (
      tester,
    ) async {
      await _pump(
        tester,
        '<pre style="margin:0 0 0 48px;text-indent:-24px">1) one\n</pre>'
        '<div>two</div>',
      );
      expect(tester.takeException(), isNull);
      expect(_left(tester, '1'), closeTo(24, 0.01));
      expect(textRect(tester, 'two').top, 14);
    });

    testWidgets('a hanging indent indents the lines after the first', (
      tester,
    ) async {
      // Chrome: `2em hanging` leaves the first line at the edge and indents
      // the others by 28px.
      await _pump(
        tester,
        '<p style="text-indent:2em hanging">aaaa bbbb cccc dddd</p>',
        width: 120,
      );
      final indent = tester.renderObject<RenderTextIndent>(
        find.byType(TextIndent),
      );
      expect(indent.debugOtherLinesInset, 28);
      expect(indent.debugFirstLineShift, -28);
      expect(_left(tester, 'c'), 28);
    });

    testWidgets('hit testing follows the moved first line', (tester) async {
      String? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<p style="margin:0 0 0 100px;text-indent:-100px">'
                    '<a href="https://example.com/a">link</a> text</p>',
                config: HtmlRenderConfig(
                  links: HtmlLinkCallbacks(onTap: (link) => tapped = link.url),
                ),
              ),
            ),
          ),
        ),
      );
      // The link is drawn at the left edge, 100px before its layout box.
      await tester.tapAt(const Offset(20, 7));
      expect(tapped, 'https://example.com/a');
    });
  });

  group('text-indent applies to block containers only', () {
    testWidgets('a superscript or shifted span does not indent again', (
      tester,
    ) async {
      // Chrome: the sup and the shifted span follow "x" directly; only the
      // paragraph's first line is indented.
      for (final inline in const [
        '<sup>2</sup>',
        '<span style="vertical-align:4px">2</span>',
        '<span style="overflow:hidden;display:inline">2</span>',
      ]) {
        await _pump(
          tester,
          '<p style="text-indent:30px;margin:0">x${inline}y</p>',
        );
        expect(_left(tester, 'x'), 30, reason: inline);
        expect(_left(tester, '2'), closeTo(44, 0.5), reason: inline);
      }
    });

    testWidgets('table cells do not inherit it', (tester) async {
      // Chrome's `table { text-indent: initial }`.
      await _pump(
        tester,
        '<div style="text-indent:30px"><table cellspacing="0" '
        'cellpadding="0"><tr><td>cell</td></tr></table></div>',
      );
      expect(_left(tester, 'c'), 0);
    });
  });

  group('a negative text-indent with inline boxes', () {
    testWidgets('hangs the bullet of an item with a footnote or a padded '
        'span', (tester) async {
      // Chrome: the bullet at 24px, the superscript right after "text",
      // and the wrapped line at 48px.
      for (final inline in const [
        '<sup>1</sup>',
        '<span style="background:#eee;padding:0 2px">1</span>',
      ]) {
        await _pump(
          tester,
          '<p style="margin:0 0 0 48px;text-indent:-24px">*&nbsp;'
          'text$inline and more words that wrap here</p>',
          width: 300,
        );
        expect(_left(tester, '*'), closeTo(24, 0.01), reason: inline);
        expect(_left(tester, '1'), greaterThan(_left(tester, 't')));
        expect(_left(tester, '1'), lessThan(_left(tester, 'a')));
        expect(_left(tester, 'w'), greaterThanOrEqualTo(48));
      }
    });

    testWidgets('gives the first line the extra width', (tester) async {
      // Chrome: the first line starts 24px before the others and is 24px
      // wider, so "bb" (which needs 238..266 of 290) stays on it.
      await _pump(
        tester,
        '<p style="margin:0;padding-left:24px;text-indent:-24px">'
        'aaaaaaaaaaaaaaaa bb cc</p>',
        width: 290,
      );
      expect(_left(tester, 'a'), 0);
      expect(_left(tester, 'b'), closeTo(238, 0.01));
    });

    testWidgets('select-all paints the selection once', (tester) async {
      await _pump(
        tester,
        '<p style="margin-left:48px;text-indent:-24px">Item one two</p>',
      );
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  // The boxes the text engine reports need not be where it draws the
  // glyphs: these look at the painted pixels. Every letter of the test
  // font is a 14px square.
  group('a moved first line is painted where it is laid out', () {
    testWidgets('an Outlook list item shows its last letters', (tester) async {
      // Chrome: "1)" at 24px, the text whole.
      for (final html in [
        '<p style="margin:0 0 0 48px;text-indent:-24px">1) No 4821'
            '${_inRed('0')}</p>',
        // Word's own markup: a bullet, no-break spaces in another font size.
        '<p class="MsoListParagraph" style="margin:0 0 0 48px;'
            'text-indent:-24px"><span style="mso-list:Ignore">1'
            '<span style="font:7.0pt \'Times New Roman\'">&nbsp;&nbsp;'
            '</span></span>No 4821${_inRed('0')}</p>',
        '<table cellspacing="0" cellpadding="0"><tr><td '
            'style="padding-left:48px"><p style="margin:0;text-indent:-24px">'
            '1) No 4821${_inRed('0')}</p></td><td>next</td></tr></table>',
      ]) {
        await _pump(tester, html);
        final zero = textRect(tester, '0');
        await _expectPainted(
          tester,
          '0',
          _red,
          zero.left,
          zero.left + 14,
          reason: html,
        );
        expect(_left(tester, '1'), closeTo(24, 0.01), reason: html);
      }
    });

    // The first line is 376px wide from 24px; five words of four letters
    // (336px) fit on it, and seven letters' width of the others wrap.
    const words = ' bbbb cccc dddd ';
    const rest = ' ffff gggg';
    for (final (align, first, last) in const [
      ('left', 24.0, 360.0),
      ('center', 44.0, 380.0),
      ('right', 64.0, 400.0),
      ('justify', 24.0, 400.0),
    ]) {
      testWidgets('text-align:$align', (tester) async {
        await _pump(
          tester,
          '<p style="margin:0 0 0 48px;text-indent:-24px;text-align:$align">'
          '${_inRed('aaaa')}$words${_inBlue('eeee')}$rest</p>',
        );
        await _expectPainted(tester, 'aaaa', _red, first, first + 56);
        await _expectPainted(tester, 'eeee', _blue, last - 56, last);
        expect(textRect(tester, 'ffff').top, greaterThan(0));
      });

      testWidgets('text-align:$align in a right-to-left block', (tester) async {
        // The mirror image: the line is 376px wide and ends at 376px, the
        // others end at 352px.
        final (left, right) = switch (align) {
          'left' => (0.0, 336.0),
          'center' => (20.0, 356.0),
          'right' => (40.0, 376.0),
          _ => (0.0, 376.0),
        };
        await _pump(
          tester,
          '<p dir="rtl" style="margin:0 48px 0 0;text-indent:-24px;'
          'text-align:$align">'
          '${_inRed('aaaa')}$words${_inBlue('eeee')}$rest</p>',
        );
        await _expectPainted(tester, 'aaaa', _red, left, left + 56);
        await _expectPainted(tester, 'eeee', _blue, right - 56, right);
        if (align == 'right') {
          expect(textRect(tester, 'gggg').right, closeTo(352, 0.01));
        }
      });
    }

    testWidgets('a right-to-left item hangs its marker', (tester) async {
      // Chrome: the line starts at 376px, the wrapped one at 352px.
      await _pump(
        tester,
        '<p dir="rtl" style="margin:0 48px 0 0;text-indent:-24px">'
        '<font color="#ff0000">1</font> \u05d0\u05d1\u05d2</p>',
      );
      await _expectPainted(tester, '1', _red, 362, 376);
    });

    testWidgets('a percentage and the hanging keyword', (tester) async {
      // 10% of the 340px block.
      await _pump(
        tester,
        '<p style="margin:0 0 0 60px;text-indent:-10%">'
        '${_inRed('aaaa')} bbbb</p>',
      );
      await _expectPainted(tester, 'aaaa', _red, 26, 82);
      // The first line at the edge, the others 10% of 400px after it.
      await _pump(
        tester,
        '<p style="margin:0;text-indent:10% hanging">'
        '${_inRed('aaaaaaaaaa')} bbbbbbbbbbbb ${_inBlue('cccccc')}</p>',
      );
      await _expectPainted(tester, 'aaaaaaaaaa', _red, 0, 140);
      await _expectPainted(tester, 'cccccc', _blue, 40, 124);
    });

    testWidgets('no-break spaces, an image and a link in the line', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final tapped = <String>[];
      final view = HtmlEmailView(
        html:
            '<p style="margin:0 0 0 100px;text-indent:-100px">'
            '<img src="cid:none" width="10" height="10">&nbsp;&nbsp;'
            '<a href="https://example.com/a" style="color:#f00;'
            'text-decoration:none">link</a> '
            '${_inBlue('text')} that wraps onto a second line</p>',
        config: HtmlRenderConfig(
          links: HtmlLinkCallbacks(onTap: (link) => tapped.add(link.url)),
        ),
      );
      await tester.pumpWidget(htmlEmailTestHost(view, scrollable: false));
      // 10px of image and two spaces before the link.
      await _expectPainted(tester, 'link', _red, 38, 94);
      await _expectPainted(tester, 'text', _blue, 108, 164);
      // The link is tapped and read where it is painted.
      final top = textRect(tester, 'link').center.dy;
      await tester.tapAt(Offset(40, top));
      await tester.tapAt(Offset(92, top));
      await tester.tapAt(Offset(36, top));
      await tester.tapAt(Offset(96, top));
      expect(tapped, ['https://example.com/a', 'https://example.com/a']);
      final link = linkNodes().single;
      var transform = link.transform ?? Matrix4.identity();
      for (var node = link.parent; node != null; node = node.parent) {
        transform = (node.transform ?? Matrix4.identity()).multiplied(
          transform,
        );
      }
      final ratio = tester.view.devicePixelRatio;
      final rect = MatrixUtils.transformRect(transform, link.rect);
      expect(rect.left / ratio, closeTo(34, 0.34));
      expect(rect.right / ratio, closeTo(98, 0.34));
      semantics.dispose();
    });

    testWidgets('an overhang longer than the block is wide', (tester) async {
      // A marker in a cell as narrow as the marker.
      await _pump(
        tester,
        '<table cellspacing="0" cellpadding="0" style="margin-left:100px"><tr>'
        '<td style="text-indent:-60px">${_inRed('1')}</td></tr></table>',
      );
      await _expectPainted(tester, '1', _red, 40, 54);
      // Image replacement: the text is hidden far outside the view.
      for (final direction in ['ltr', 'rtl']) {
        await _pump(
          tester,
          '<div dir="$direction" style="margin:0 150px;text-indent:-9999px">'
          '${_inRed('Logo')}</div>',
        );
        expect(await paintedInk(tester, [_red]), [null], reason: direction);
        expect(
          _left(tester, 'Logo'),
          closeTo(direction == 'ltr' ? 150 - 9999 : 250 + 9999 - 56, 0.01),
          reason: direction,
        );
      }
    });

    testWidgets('links in the overhang are tapped in both directions', (
      tester,
    ) async {
      for (final (direction, words, taps) in const [
        // The first word at the start edge, the second after a space.
        ('ltr', ('aaaa', 'bbbb'), (28.0, 98.0)),
        // Left-to-right words in a right-to-left block keep their order:
        // the second ends the line at its start edge.
        ('rtl', ('aaaa', 'bbbb'), (302.0, 372.0)),
        (
          'rtl',
          ('\u05d0\u05d1\u05d2\u05d3', '\u05d4\u05d5\u05d6\u05d7'),
          (372.0, 302.0),
        ),
      ]) {
        final tapped = <String>[];
        await pumpHtmlEmail(
          tester,
          '<p dir="$direction" style="margin:0 140px;text-indent:-140px">'
          '<a href="https://example.com/1">${words.$1}</a> '
          '<a href="https://example.com/2">${words.$2}</a></p>',
          config: HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: (link) => tapped.add(link.url)),
          ),
          scrollable: false,
        );
        await tester.tapAt(Offset(taps.$1, 7));
        await tester.tapAt(Offset(taps.$2, 7));
        expect(tapped, [
          'https://example.com/1',
          'https://example.com/2',
        ], reason: '$direction ${words.$1}');
      }
    });

    testWidgets('the overhang of a paragraph that scrolls sideways is painted '
        'and tapped', (tester) async {
      final tapped = <String>[];
      // A long word may need a scroller; the first text fits, the second
      // one does not.
      for (final text in ['${'x' * 18} y', '${'x' * 40} y']) {
        for (final rtl in [false, true]) {
          tapped.clear();
          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  child: HtmlEmailView(
                    html:
                        '<div dir="${rtl ? 'rtl' : 'ltr'}"><p style="margin:'
                        '0 80px;text-indent:-56px;font-size:14px;'
                        'white-space:nowrap">'
                        '<a href="https://a.example/" style="color:#ff0000;'
                        'text-decoration:none">12</a> $text</p></div>',
                    config: HtmlRenderConfig(
                      links: HtmlLinkCallbacks(
                        onTap: (link) => tapped.add(link.url),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final reason = '$text, rtl: $rtl';
          final ink = (await paintedInk(tester, [_red])).single;
          expect(ink, isNotNull, reason: reason);
          expect(
            rtl ? 400 - ink!.right : ink!.left,
            closeTo(24, 0.34),
            reason: reason,
          );
          expect(ink.width, closeTo(28, 0.67), reason: reason);
          await tester.tapAt(ink.center);
          await tester.pump(const Duration(seconds: 1));
          expect(tapped, ['https://a.example/'], reason: reason);
        }
      }
    });

    testWidgets('a find and a selection highlight the painted text', (
      tester,
    ) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await pumpHtmlEmail(
        tester,
        '<p style="margin:0 0 0 48px;text-indent:-24px">'
        '${_inRed('aaaa')} bbbb cccc dddd eeee ffff</p>',
        controller: controller,
        scrollable: false,
      );
      controller.find('aaaa');
      await tester.pump();
      final found = controller.debugHighlightRects.matches.single;
      expect(found.left, closeTo(24, 0.01));
      expect(found.right, closeTo(80, 0.01));
      controller.clearFind();
      await tester.pump();
      await _expectPainted(tester, 'aaaa', _red, 24, 80);
      controller.selectAll();
      await tester.pump();
      expect(controller.selectedText, 'aaaa bbbb cccc dddd eeee ffff');
    });

    testWidgets('at a larger text scale the indentation keeps its size', (
      tester,
    ) async {
      // Like the margin it hangs in, a CSS length.
      for (final indent in const [-24, 24]) {
        await pumpHtmlEmail(
          tester,
          '<p style="margin:0 0 0 48px;text-indent:${indent}px">'
          '${_inRed('aa')} bbbb cccc dddd eeee ffff</p>',
          textScale: 2,
          scrollable: false,
        );
        await _expectPainted(
          tester,
          'aa',
          _red,
          48.0 + indent,
          48.0 + indent + 56,
          reason: '$indent',
        );
      }
    });

    testWidgets('tab stops count from the start edge of the block', (
      tester,
    ) async {
      // Chrome: stops at multiples of 8 spaces (112px) from the block's
      // edge at 48px, before it too.
      await _pump(
        tester,
        '<p style="margin:0 0 0 48px;text-indent:-24px;white-space:pre-wrap">'
        '1\t${_inRed('aa')}</p>',
      );
      await _expectPainted(tester, 'aa', _red, 48, 76);
      await _pump(
        tester,
        '<p style="margin:0 0 0 48px;text-indent:24px;white-space:pre-wrap">'
        '1\t${_inRed('aa')}</p>',
      );
      await _expectPainted(tester, 'aa', _red, 160, 188);
    });
  });

  group('the overhang in intrinsic widths', () {
    testWidgets('a shrink-to-fit box is as wide as what it shows', (
      tester,
    ) async {
      // Chrome: padding 48px, less the 24px the text starts in it, and
      // six letters.
      const item = '<p style="margin:0;text-indent:-24px">1) aaa</p>';
      for (final (html, reason) in const [
        (
          '<table cellspacing="0" cellpadding="0"><tr>'
              '<td style="padding-left:48px">$item</td><td>x</td></tr></table>',
          'table cell',
        ),
        (
          '<div><span style="display:inline-block;padding-left:48px">$item'
              '</span>x</div>',
          'inline-block',
        ),
        (
          '<div style="float:left;padding-left:48px">$item</div>'
              '<div style="float:left">x</div>',
          'float',
        ),
      ]) {
        await _pump(tester, html);
        expect(_left(tester, '1'), closeTo(24, 0.01), reason: reason);
        expect(textRect(tester, 'aaa').top, 0, reason: reason);
        expect(_left(tester, 'x'), closeTo(24 + 6 * 14, 0.01), reason: reason);
      }
    });

    testWidgets('a shrink-to-fit box is as wide as a first line of one word', (
      tester,
    ) async {
      // Chrome: 48px of padding and eight letters, less the 24px the word
      // hangs out.
      for (final style in ['', 'white-space:nowrap;']) {
        for (final text in ['aaaaaaaa', 'aaaaaaaa<br>bb']) {
          await _pump(
            tester,
            '<div style="float:left;padding-left:48px">'
            '<p style="margin:0;${style}text-indent:-24px">$text</p></div>'
            '<div style="float:left">x</div>',
          );
          expect(
            _left(tester, 'x'),
            closeTo(48 + 8 * 14 - 24, 0.01),
            reason: '$style $text',
          );
        }
      }
    });

    testWidgets('min-content is not wider than max-content with kerning', (
      tester,
    ) async {
      await tester.runAsync(loadHtmlTestFonts);
      for (final indent in ['24px', '-24px', '24px hanging', '-9999px']) {
        debugCheckIntrinsicSizes = true;
        try {
          await pumpHtmlEmail(
            tester,
            '<table><tr><td><p style="text-indent:$indent">AVAVToTa</p></td>'
            '<td>x</td></tr></table>',
            config: const HtmlRenderConfig(defaultFontFamily: htmlTestSans),
          );
        } finally {
          debugCheckIntrinsicSizes = false;
        }
        expect(tester.takeException(), isNull, reason: indent);
      }
    });

    testWidgets('min-content counts the first word with its indentation', (
      tester,
    ) async {
      // Chrome: a column squeezed to its longest word, the first one,
      // which hangs 24px out or starts 30px in. It stays on its line.
      for (final (indent, padding, width) in const [
        (-24, 24, 24 + 8 * 14 - 24),
        (30, 0, 30 + 8 * 14),
      ]) {
        await _pump(
          tester,
          '<table cellspacing="0" cellpadding="0" style="width:1px"><tr>'
          '<td style="padding-left:${padding}px"><p style="margin:0;'
          'text-indent:${indent}px">aaaaaaaa b</p></td><td>x</td></tr>'
          '</table>',
        );
        expect(_left(tester, 'x'), closeTo(width, 0.01), reason: '$indent');
        expect(textRect(tester, 'aaaaaaaa').top, 0, reason: '$indent');
        expect(textRect(tester, 'b').top, 14, reason: '$indent');
      }
    });

    testWidgets('min-content counts a leading inline box with the '
        'indentation, not the word after it', (tester) async {
      // Chrome: 30px and the 20px box are narrower than the word.
      for (final (box, width) in const [(20, 8 * 14), (100, 130)]) {
        await _pump(
          tester,
          '<table cellspacing="0" cellpadding="0" style="width:1px"><tr>'
          '<td><p style="margin:0;text-indent:30px">'
          '<span style="display:inline-block;width:${box}px">c</span> '
          'aaaaaaaa b</p></td><td>x</td></tr></table>',
        );
        expect(_left(tester, 'x'), closeTo(width, 0.01), reason: '$box');
      }
    });
  });
}
