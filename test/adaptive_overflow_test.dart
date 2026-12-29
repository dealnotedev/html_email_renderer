import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/layout/block_overflow_scroll.dart';
import 'package:html_email_renderer/src/rendering/layout/css_table/render_css_table.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fixtures.dart';
import 'support/hosts.dart';
import 'support/html_geometry.dart';
import 'support/perf.dart';
import 'support/perf_budget.dart';
import 'support/test_fonts.dart';
import 'support/test_images.dart';

// HtmlOverflowStrategy.adaptive, the default: the message reflows like under
// `clip`, no word, number or nowrap run of a table is cut, and the innermost
// block that still does not fit scrolls sideways on its own.

const _config = HtmlRenderConfig(defaultFontFamily: htmlTestSans);

const _clip = HtmlRenderConfig(
  defaultFontFamily: htmlTestSans,
  overflow: HtmlOverflowStrategy.clip,
);

/// The words of the message, `(word, rect in the view, lines it takes)`.
List<(String, Rect, int)> _words(WidgetTester tester) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  final words = <(String, Rect, int)>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    for (final match in RegExp(r'[^\s\u00a0\ufffc\u200b]+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: match.start, extentOffset: match.end),
      );
      if (boxes.isEmpty) continue;
      final rect = boxes
          .map((box) => box.toRect())
          .reduce((a, b) => a.expandToInclude(b));
      words.add((
        match[0]!,
        MatrixUtils.transformRect(
          paragraph.getTransformTo(null),
          rect,
        ).shift(-view),
        {for (final box in boxes) box.top.round()}.length,
      ));
    }
  }
  return words;
}

Rect _word(WidgetTester tester, String word) =>
    _words(tester).firstWhere((entry) => entry.$1 == word).$2;

/// The words broken over several lines.
List<String> _broken(WidgetTester tester) => [
  for (final (word, _, lines) in _words(tester))
    if (lines > 1) word,
];

/// The words drawn over another word.
List<String> _overlapping(WidgetTester tester) {
  final words = _words(tester);
  return [
    for (final (word, rect, _) in words)
      if (words.any(
        (other) =>
            !identical(other.$2, rect) &&
            other.$2.deflate(1).overlaps(rect.deflate(1)),
      ))
        word,
  ];
}

/// The block scrollers of the message that scroll, outermost first.
List<RenderBlockScrollViewport> _scrollers(WidgetTester tester) => tester
    .renderObjectList<RenderBlockScrollViewport>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(HtmlBlockScroller),
      ),
    )
    .where((scroller) => scroller.overflows)
    .toList();

ScrollPosition _position(RenderBlockScrollViewport scroller) =>
    scroller.offset as ScrollPosition;

/// The words outside the view that no block scroller brings into it.
List<String> _unreachable(WidgetTester tester) {
  final view = tester.getRect(find.byType(HtmlEmailView));
  final words = <String>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    RenderObject? node = paragraph;
    while (node != null &&
        !(node is RenderBlockScrollViewport && node.overflows)) {
      node = node.parent;
    }
    if (node != null) continue;
    final rect = MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & Size(paragraph.textSize.width, paragraph.size.height),
    );
    if (rect.right > view.right + 1 || rect.left < view.left - 1) {
      words.add(paragraph.text.toPlainText());
    }
  }
  return words;
}

/// A range pasted from Excel into Outlook: 64px columns of numbers.
String _excel(int columns) {
  final width = 64 * columns;
  final rows = [
    for (var row = 0; row < 3; row++)
      '<tr>${[for (var column = 0; column < columns; column++) '<td nowrap width="64" style="padding:0 1px">'
            '<p align="right" style="margin:0">${(row + 1) * 12345 + column}.5</p></td>'].join()}</tr>',
  ];
  return '<table width="$width" cellspacing="0" style="border-collapse:'
      'collapse;width:${width * 0.75}pt">${rows.join()}</table>';
}

const _header = [
  'Order',
  'Date',
  'Customer',
  'Product',
  'Quantity',
  'Price',
  'Discount',
  'Net',
  'Tax',
  'Total',
];
const _order = [
  'A-10291',
  '14 January',
  'Wilhelmina',
  'Wireless headphones',
  '2',
  '1,299.00',
  '10.00%',
  '2,338.20',
  '444.26',
  '2,782.46',
];

String _orders(String attributes, {int columns = 10}) =>
    '<table border="1" cellpadding="4" $attributes>'
    '<tr>${_header.take(columns).map((name) => '<th>$name</th>').join()}</tr>'
    '<tr>${_order.take(columns).map((cell) => '<td>$cell</td>').join()}</tr>'
    '</table>';

/// A newsletter of fixed 600px layout tables around [content].
String _newsletter(String content) =>
    '<table width="100%" cellspacing="0" bgcolor="#eeeeee"><tr>'
    '<td align="center" style="padding:0">'
    '<table width="600" cellspacing="0" bgcolor="#ffffff">'
    '<tr><td style="padding:24px"><h1 style="font-size:28px">Welcome</h1>'
    '<p>A few things we would like to share with you this week.</p></td></tr>'
    '<tr><td><table width="600" cellspacing="0"><tr>'
    '<td width="300" style="padding:12px">The first product of the list, in '
    'a column of its own.</td>'
    '<td width="300" style="padding:12px">The second product of the list, '
    'beside the first.</td></tr></table></td></tr>'
    '<tr><td style="padding:24px">$content</td></tr>'
    '</table></td></tr></table>';

void main() {
  group('a wide table', () {
    testWidgets('pasted from Excel keeps its numbers apart and scrolls', (
      tester,
    ) async {
      await pumpHtmlEmail(tester, _excel(12), width: 360, config: _config);
      expect(_overlapping(tester), isEmpty);
      expect(_broken(tester), isEmpty);
      final scroller = _scrollers(tester).single;
      expect(scroller.size.width, 360);
      expect(_unreachable(tester), isEmpty);
      // A touch drag brings the last column into the view.
      final last = _word(tester, '12356.5');
      expect(last.left, greaterThan(360));
      await tester.dragFrom(
        tester.getTopLeft(find.byType(HtmlEmailView)) + const Offset(200, 10),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();
      expect(_word(tester, '12356.5').right, lessThanOrEqualTo(360.5));
    });

    for (final (name, attributes) in [
      ('a fixed width', 'width="900"'),
      ('a full width', 'width="100%"'),
      ('no width', ''),
      ('a fixed layout', 'width="900" style="table-layout:fixed"'),
      (
        'a fixed layout and a full width',
        'width="100%" style="table-layout:fixed"',
      ),
      ('a min-width', 'style="min-width:900px"'),
    ]) {
      testWidgets('with $name keeps its words whole and scrolls alone', (
        tester,
      ) async {
        await pumpHtmlEmail(
          tester,
          '<p>Here is the export of all the orders of the last seven days.</p>'
          '${_orders(attributes)}',
          width: 360,
          config: _config,
        );
        expect(_broken(tester), isEmpty);
        expect(_overlapping(tester), isEmpty);
        expect(_unreachable(tester), isEmpty);
        expect(_scrollers(tester), hasLength(1));
        // The text around the table wraps in the view.
        expect(_word(tester, 'days.').right, lessThanOrEqualTo(360));
      });
    }

    testWidgets('of six columns does not break its amounts', (tester) async {
      await pumpHtmlEmail(
        tester,
        '<table width="640" cellpadding="8" border="1"><tr><td>SKU-10442</td>'
        '<td>Replacement cartridge</td><td>12</td><td>12,499.00</td>'
        '<td>2,374.81</td><td>14,998.80</td></tr></table>',
        width: 360,
        config: _config,
      );
      expect(_broken(tester), isEmpty);
      expect(_unreachable(tester), isEmpty);
    });

    testWidgets('that fits when its words wrap does not scroll', (
      tester,
    ) async {
      final html = _orders('width="600"', columns: 5);
      await pumpHtmlEmail(tester, html, width: 360, config: _clip);
      final clipped = geometryOf(tester, find.byType(HtmlEmailView));
      await pumpHtmlEmail(tester, html, width: 360, config: _config);
      expect(geometryOf(tester, find.byType(HtmlEmailView)), clipped);
      expect(_scrollers(tester), isEmpty);
    });

    testWidgets('narrows only the columns that can give up width', (
      tester,
    ) async {
      // Squeezed in proportion, "Sidebar" would break.
      await pumpHtmlEmail(
        tester,
        '<table width="600" cellspacing="0" cellpadding="0"><tr>'
        '<td>Sidebar</td><td>${_orders('', columns: 5)}</td></tr></table>',
        width: 360,
        config: _config,
      );
      expect(_broken(tester), isEmpty);
      expect(_unreachable(tester), isEmpty);
      // The table inside scrolls beside it.
      final scroller = _scrollers(tester).single;
      expect(scroller.size.width, lessThan(330));
      expect(_word(tester, 'Sidebar').left, 0);
    });

    testWidgets('of fixed-layout columns reflows when their words fit', (
      tester,
    ) async {
      // Under clip the second column starts at 300 and is cut off.
      await pumpHtmlEmail(
        tester,
        '<table width="600" style="table-layout:fixed" cellspacing="0" '
        'cellpadding="0"><tr><td width="300">Left column words</td>'
        '<td width="300">Right column words</td></tr></table>',
        width: 360,
        config: _config,
      );
      expect(_word(tester, 'Right').left, 180);
      expect(_scrollers(tester), isEmpty);
    });

    testWidgets('of small tables scrolls as a whole', (tester) async {
      await pumpHtmlEmail(
        tester,
        '<table border="1"><tr>${[for (var i = 0; i < 8; i++) '<td><table><tr><td>Go$i</td><td>Stop$i</td></tr></table>'
              '</td>'].join()}</tr></table>',
        width: 360,
        config: _config,
      );
      expect(_scrollers(tester), hasLength(1));
      expect(_scrollers(tester).single.size.width, 360);
      expect(_unreachable(tester), isEmpty);
    });

    testWidgets('floated or inline scrolls too', (tester) async {
      for (final attributes in [
        'align="left"',
        'style="display:inline-table"',
      ]) {
        await pumpHtmlEmail(
          tester,
          '${_orders(attributes)}<p style="clear:both">after</p>',
          width: 360,
          config: _config,
        );
        expect(_scrollers(tester), hasLength(1), reason: attributes);
        expect(_unreachable(tester), isEmpty, reason: attributes);
      }
    });
  });

  group('long tokens', () {
    const url =
        'https://tracking.example.com/c/eJwVy0EOwiAQAMDXyG5DWFjaPXAxfVnXLU'
        'VioqbA/0t6mstkUtFKSURSWUQ1GPbecRHUiEEs';

    testWidgets('a URL breaks instead of widening its table', (tester) async {
      await pumpHtmlEmail(
        tester,
        '<table width="100%" border="1" cellpadding="4">'
        '<tr><td>Link</td><td>$url</td></tr>'
        '<tr><td>Amount</td><td>1,299.00</td></tr></table>',
        width: 360,
        config: _config,
      );
      expect(_scrollers(tester), isEmpty);
      expect(_broken(tester), [url]);
      expect(_unreachable(tester), isEmpty);
    });

    testWidgets('a large word scrolls in its cell, the newsletter does not', (
      tester,
    ) async {
      await pumpHtmlEmail(
        tester,
        _newsletter('<h1 style="font-size:46px">Congratulations!</h1>'),
        width: 360,
        config: _config,
      );
      expect(_broken(tester), isEmpty);
      final scroller = _scrollers(tester).single;
      expect(scroller.size.width, 312);
      expect(_unreachable(tester), isEmpty);
    });
  });

  group('a newsletter', () {
    testWidgets('is laid out exactly like under clip', (tester) async {
      final messages = {
        for (final name in syntheticFixtures())
          name: readSyntheticFixture(name),
        for (final directory in ['emails', 'calibration'])
          for (final file in Directory(
            'test/fixtures/$directory',
          ).listSync().whereType<File>())
            file.uri.pathSegments.last: file.readAsStringSync(),
      };
      for (final MapEntry(key: name, value: html) in messages.entries) {
        for (final width in [320.0, 390.0, 680.0]) {
          await pumpHtmlEmail(tester, html, width: width, config: _clip);
          final clipped = geometryOf(tester, find.byType(HtmlEmailView));
          await pumpHtmlEmail(tester, html, width: width, config: _config);
          expect(
            geometryOf(tester, find.byType(HtmlEmailView)),
            clipped,
            reason: '$name at $width',
          );
        }
      }
    });

    testWidgets('of 600px tables never scrolls sideways', (tester) async {
      final html = _newsletter('<p>Read on.</p>');
      for (final width in [320.0, 360.0, 390.0, 680.0]) {
        await pumpHtmlEmail(tester, html, width: width, config: _clip);
        final clipped = geometryOf(tester, find.byType(HtmlEmailView));
        await pumpHtmlEmail(tester, html, width: width, config: _config);
        expect(geometryOf(tester, find.byType(HtmlEmailView)), clipped);
        expect(_scrollers(tester), isEmpty);
        expect(_unreachable(tester), isEmpty);
      }
    });

    testWidgets('keeps its place around a wide table that scrolls', (
      tester,
    ) async {
      // Under clip the table widens the newsletter around it, whose text is
      // then cut off as well.
      await pumpHtmlEmail(
        tester,
        _newsletter(_orders('width="100%"')),
        width: 360,
        config: _config,
      );
      final scroller = _scrollers(tester).single;
      expect(scroller.size.width, 312);
      expect(_word(tester, 'week.').right, lessThanOrEqualTo(336));
      expect(_word(tester, 'second').left, greaterThanOrEqualTo(180));
      expect(_unreachable(tester), isEmpty);
    });

    testWidgets('with a larger min-width narrows to the view', (tester) async {
      // The frame of Google's account mails, and a receipt whose stylesheet
      // got lost when it was forwarded.
      const row =
          '<tr><td>Annual plan for a team of twenty</td>'
          '<td align="right">1,249.00</td></tr>';
      for (final html in [
        '<table width="100%" style="min-width:348px"><tr><td>'
            '<p style="text-align:right">right aligned</p></td></tr></table>',
        '<table width="600" align="center" style="min-width:600px"><tr><td>'
            '<table width="100%">$row</table></td></tr></table>',
        '<table style="min-width:600px">$row</table>',
      ]) {
        await pumpHtmlEmail(tester, html, width: 344, config: _config);
        expect(_scrollers(tester), isEmpty, reason: html);
        expect(_unreachable(tester), isEmpty, reason: html);
        final right = [
          for (final (_, rect, _) in _words(tester)) rect.right,
        ].reduce(math.max);
        expect(right, inInclusiveRange(300, 344), reason: html);
      }
    });

    testWidgets('keeps the words of a box with a percentage width and a '
        'max-width', (tester) async {
      for (final style in ['width:100%;max-width:150px', 'max-width:150px']) {
        await pumpHtmlEmail(
          tester,
          '<table width="600"><tr><td><div style="$style">Example Store</div>'
          '</td><td nowrap>Order number 1234-5678-9012 placed on Monday</td>'
          '</tr></table>',
          width: 360,
          config: _config,
        );
        expect(_broken(tester), isEmpty, reason: style);
        expect(_scrollers(tester), hasLength(1), reason: style);
      }
    });

    testWidgets('keeps its pictures recognizable', (tester) async {
      Future<double> picture(String html, {double textScale = 1}) async {
        await pumpHtmlEmail(
          tester,
          html,
          width: 320,
          textScale: textScale,
          config: _config,
        );
        return tester.getRect(find.byType(RawImage)).width;
      }

      String order(String attributes) =>
          '<table $attributes cellpadding="8"><tr>'
          '<td width="100"><img src="$kOnePixelPng" width="100" height="100">'
          '</td><td>Kabelgebundene Studiokopfhoerer</td>'
          '<td nowrap>1,249.00</td></tr></table>';
      // The table narrows because another one is too wide for the view.
      final beside = await picture(
        '<table><tr><td>${_orders('')}</td></tr>'
        '<tr><td>${order('width="100%"')}</td></tr></table>',
      );
      expect(beside, greaterThanOrEqualTo(40));
      expect(_broken(tester), isEmpty);
      expect(_unreachable(tester), isEmpty);
      // It scrolls because its words do not fit.
      for (final attributes in ['width="600"', 'width="100%"', '']) {
        expect(
          await picture(order(attributes), textScale: 2),
          greaterThanOrEqualTo(40),
          reason: attributes,
        );
        expect(_scrollers(tester), hasLength(1));
      }
    });

    testWidgets('wider than its wrapper stays as it is when the view shows '
        'it', (tester) async {
      // A block a little wider than its centred wrapper on a tablet.
      const html =
          '<div style="max-width:600px;margin:0 auto">'
          '<div style="width:600px;padding:20px;background:#eeeeee">'
          '<p style="text-align:right">right aligned</p></div></div>';
      await pumpHtmlEmail(tester, html, width: 680, config: _clip);
      final clipped = geometryOf(tester, find.byType(HtmlEmailView));
      await pumpHtmlEmail(tester, html, width: 680, config: _config);
      expect(geometryOf(tester, find.byType(HtmlEmailView)), clipped);
      expect(_scrollers(tester), isEmpty);
      // On a phone it has to scroll.
      await pumpHtmlEmail(tester, html, width: 360, config: _config);
      expect(_scrollers(tester), hasLength(1));
    });

    testWidgets('stays as under clip when nothing covers its wide content', (
      tester,
    ) async {
      const badge =
          '<div style="position:relative;width:40px;height:20px"><span '
          'style="position:absolute;top:0;left:0;white-space:nowrap">Sale ends '
          'today at midnight</span></div>';
      List<(String, Rect, int)> visible() => [
        for (final word in _words(tester))
          if (!word.$2.isEmpty) word,
      ];
      for (final html in [
        // A label over its small box, also beside another column.
        badge,
        '<div style="display:flex"><div style="flex:1">$badge</div>'
            '<div style="width:60px">Next</div></div>',
        // A full-bleed block in a padded column.
        '<div style="padding:0 20px"><div style="width:100vw;'
            'margin-left:calc(50% - 50vw)">Full bleed</div></div>',
      ]) {
        await pumpHtmlEmail(tester, html, width: 800, config: _clip);
        final clipped = visible();
        await pumpHtmlEmail(tester, html, width: 800, config: _config);
        expect(visible(), clipped, reason: html);
        expect(_scrollers(tester), isEmpty, reason: html);
      }
    });

    testWidgets('keeps a button wider than its narrow column whole', (
      tester,
    ) async {
      const button =
          '<a href="https://e.com" style="display:inline-block;'
          'white-space:nowrap;padding:8px 20px">'
          'A rather long button label that does not wrap</a>';
      String column(String content) =>
          '<div style="max-width:300px;margin:0 auto"><p>$content</p></div>';
      for (final content in [button, 'Go $button', '$button and text']) {
        final html = column(content);
        await pumpHtmlEmail(tester, html, width: 360, config: _clip);
        final clipped = geometryOf(tester, find.byType(HtmlEmailView));
        await pumpHtmlEmail(tester, html, width: 360, config: _config);
        expect(geometryOf(tester, find.byType(HtmlEmailView)), clipped);
        expect(_scrollers(tester), isEmpty, reason: content);
      }
    });

    testWidgets('with two wide tables side by side scrolls each', (
      tester,
    ) async {
      final table = _orders('', columns: 4);
      await pumpHtmlEmail(
        tester,
        '<table width="600" cellspacing="0" cellpadding="0"><tr>'
        '<td>$table</td><td>$table</td></tr></table>',
        width: 400,
        config: _config,
      );
      // Neither reaches over the other.
      expect(_scrollers(tester), hasLength(2));
      expect(_unreachable(tester), isEmpty);
    });
  });

  group('a wide block', () {
    final line = List.generate(60, (i) => 'word$i').join(' ');

    testWidgets('a long <pre> line scrolls, not the table around it', (
      tester,
    ) async {
      await pumpHtmlEmail(
        tester,
        '<table width="100%"><tr><td><pre>$line</pre>'
        '<p>Text that wraps in its cell as usual, however long it is.</p>'
        '</td></tr></table>',
        width: 360,
        config: _config,
      );
      expect(_scrollers(tester), hasLength(1));
      expect(_unreachable(tester), isEmpty);
      expect(_word(tester, 'is.').right, lessThanOrEqualTo(360));
    });

    for (final (name, html) in [
      (
        'of a fixed width',
        '<div style="width:600px;text-align:right">Total '
            '<a href="https://e.com/p">PAYNOW</a></div>',
      ),
      ('that does not wrap', '<p style="white-space:nowrap">LINE PAYNOW</p>'),
      (
        'with a nowrap run',
        '<p>Text <span style="white-space:nowrap">LINE</span> PAYNOW</p>',
      ),
      (
        'of flex items',
        '<div style="display:flex">'
            '<div style="flex:0 0 400px">One</div>'
            '<div style="flex:0 0 200px">PAYNOW</div></div>',
      ),
      (
        'the author scrolls',
        '<div style="overflow-x:auto"><div style="width:900px;'
            'text-align:right">PAYNOW</div></div>',
      ),
      (
        'floated',
        '<div style="float:left;width:600px;text-align:right">PAYNOW</div>',
      ),
    ]) {
      testWidgets('$name can be reached', (tester) async {
        await pumpHtmlEmail(
          tester,
          html.replaceAll('LINE', line),
          width: 390,
          config: _config,
        );
        expect(_unreachable(tester), isEmpty);
        final scroller = _scrollers(tester).single;
        final position = _position(scroller);
        await tester.dragFrom(
          scroller.localToGlobal(scroller.size.center(Offset.zero)),
          const Offset(-300, 0),
        );
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(100));
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        expect(_word(tester, 'PAYNOW').right, lessThanOrEqualTo(390.5));
      });
    }

    testWidgets('a line that only fits without text scaling scrolls', (
      tester,
    ) async {
      const html = '<p style="white-space:nowrap">Order 1029-4402</p>';
      await pumpHtmlEmail(tester, html, width: 320, config: _config);
      expect(_scrollers(tester), isEmpty);
      await pumpHtmlEmail(
        tester,
        html,
        width: 320,
        textScale: 3.5,
        config: _config,
      );
      expect(_scrollers(tester), hasLength(1));
      expect(_unreachable(tester), isEmpty);
    });

    testWidgets('a line of inline-blocks that does not wrap scrolls', (
      tester,
    ) async {
      final links = [
        for (final label in ['Dashboard', 'Settings', 'Documentation', 'Help'])
          '<a href="https://e.com" style="display:inline-block;'
              'padding:0 14px">$label</a>',
      ].join();
      for (final html in [
        '<div style="white-space:nowrap">$links</div>',
        '<table><tr><td nowrap>$links</td></tr></table>',
        '<p style="white-space:nowrap">${'<span style="padding:0 9px">one of '
                'many</span> ' * 5}</p>',
      ]) {
        await pumpHtmlEmail(tester, html, width: 320, config: _config);
        expect(_scrollers(tester), hasLength(1), reason: html);
        expect(_unreachable(tester), isEmpty, reason: html);
      }
    });

    testWidgets('a line of no-break spaces does not scroll', (tester) async {
      // What keeps the Gmail app from narrowing a newsletter.
      HtmlRenderReport? report;
      final spaces = '&nbsp; ' * 90;
      await pumpHtmlEmail(
        tester,
        '<p>Hello</p><div style="white-space:nowrap">$spaces</div>'
        '<div>${'&nbsp;' * 120}</div>',
        width: 360,
        config: _config.copyWith(onRenderReport: (value) => report = value),
      );
      expect(_scrollers(tester), isEmpty);
      await tester.pump();
      expect(report!.wideContent, isEmpty);
    });

    testWidgets('an empty spacer or a responsive width does not scroll', (
      tester,
    ) async {
      await pumpHtmlEmail(
        tester,
        '<div style="width:600px;height:10px;background:#eeeeee">&nbsp;</div>'
        '<div style="width:600px;max-width:100%">A responsive block.</div>'
        '<div style="min-width:600px">Text that reflows.</div>',
        width: 360,
        config: _config,
      );
      expect(_scrollers(tester), isEmpty);
    });
  });

  testWidgets('right-to-left content starts at its right edge', (tester) async {
    await pumpHtmlEmail(
      tester,
      '<div dir="rtl">${_orders('')}</div>',
      width: 360,
      config: _config,
    );
    final position = _position(_scrollers(tester).single);
    expect(position.pixels, position.maxScrollExtent);
    expect(_word(tester, 'Order').right, inInclusiveRange(340, 360));
    // Also after the view changed its width.
    await pumpHtmlEmail(
      tester,
      '<div dir="rtl">${_orders('')}</div>',
      width: 300,
      config: _config,
    );
    expect(_word(tester, 'Order').right, inInclusiveRange(280, 300));
    // Once the reader scrolled it, it keeps its distance from that edge.
    position.jumpTo(20);
    await tester.pump();
    final distance = position.maxScrollExtent - 20;
    for (final width in [280.0, 290.0, 300.0]) {
      await pumpHtmlEmail(
        tester,
        '<div dir="rtl">${_orders('')}</div>',
        width: width,
        config: _config,
      );
      expect(
        position.maxScrollExtent - position.pixels,
        moreOrLessEquals(distance),
        reason: '$width',
      );
    }
  });

  testWidgets('a long link is tapped past its narrow box', (tester) async {
    const word = 'Donaudampfschifffahrtsgesellschaft';
    for (final (html, hits) in const [
      (
        '<div style="width:100px"><a href="https://a.b/">$word</a></div>'
            '<p>after</p>',
        true,
      ),
      // What is drawn over it takes the tap.
      (
        '<div style="position:relative"><div style="width:100px">'
            '<a href="https://a.b/">$word</a></div><p>after</p>'
            '<div style="position:absolute;top:0;left:150px">On top of it</div>'
            '</div>',
        false,
      ),
    ]) {
      final taps = <String>[];
      await pumpHtmlEmail(
        tester,
        html,
        width: 700,
        config: _config.copyWith(
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      final link = _word(tester, word);
      expect(link.width, greaterThan(200));
      await tester.tapAt(Offset(link.left + 50, link.center.dy));
      expect(taps, hasLength(1));
      await tester.tapAt(Offset(link.left + 180, link.center.dy));
      expect(taps, hasLength(hits ? 2 : 1), reason: html);
    }
  });

  testWidgets('inline tables keep their baseline when one gives up width', (
    tester,
  ) async {
    // The second layout asks for the baseline the first one estimated:
    // debug builds report a different answer.
    await pumpHtmlEmail(
      tester,
      '<table border="1" style="display:inline-table"><tr><td><span '
      'style="white-space:nowrap">be1 1.234,50</span></td></tr></table> '
      '<table width="400" style="display:inline-table"><tr><td nowrap>'
      'longerwordhere17 Total18 \u6f22\u5b5719 longerwordhere20</td></tr>'
      '</table>longerwordhere25',
      width: 320,
      textScale: 1.3,
      config: _config,
    );
    expect(tester.takeException(), isNull);
    expect(_scrollers(tester), isNotEmpty);
  });

  for (final (name, content) in [
    (
      'the text of a cell',
      '<td>Donaudampfschifffahrtsgesellschaft418<table align="left" '
          'style="width:50%"><tr><td>Donaudampfschifffahrtsgesellschaft442'
          '</td></tr></table></td>',
    ),
    (
      'the text of the second cell',
      '<td>word</td><td><p>Donaudampfschifffahrtsgesellschaft<table '
          'align="left" style="width:50%"><tr><td>'
          '<p>https://example.com/a/long/path?q=437</p></td></tr></table></p>'
          '</td>',
    ),
  ]) {
    testWidgets('an inline table with a float in $name keeps its baseline', (
      tester,
    ) async {
      // The empty table makes the message lay out twice; the baseline
      // estimated before the first time has to be the one asked for then.
      await pumpHtmlEmail(
        tester,
        '<p style="white-space:nowrap"><table style="display:inline-block">'
        '<tr><td></td></tr></table><table style="display:inline-table"><tr>'
        '$content</tr></table></p>',
        width: 800,
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
      expect(_scrollers(tester), isNotEmpty);
    });
  }

  testWidgets('another text scale keeps the semantics tree consistent', (
    tester,
  ) async {
    // The line scrolls in the layout and turns out to fit the view: Flutter
    // asserts when a semantics boundary is taken back in one frame.
    const html =
        '<div dir="rtl"><div style="display:grid;'
        'grid-template-columns:auto 1fr"><p>'
        '<span style="white-space:nowrap">&nbsp; \u{1f600} a '
        'unbreakablelongwordhere \u2022 Total</span> <img width="63" '
        'height="24" align="left"></p></div></div>';
    final semantics = tester.ensureSemantics();
    for (final scale in [1.3, 1.6, 1.3]) {
      await pumpHtmlEmail(tester, html, width: 375, textScale: scale);
      expect(tester.takeException(), isNull, reason: '$scale');
    }
    semantics.dispose();
  });

  testWidgets('a rotation reflows and scrolls again', (tester) async {
    final html = _newsletter(_orders('width="100%"'));
    Future<HtmlGeometry> at(double width, HtmlRenderConfig config) async {
      await pumpHtmlEmail(tester, html, width: width, config: config);
      return geometryOf(tester, find.byType(HtmlEmailView));
    }

    final phone = await at(360, _config);
    // At 1000 the table fits: exactly the layout under clip.
    final wide = await at(1000, _config);
    expect(_scrollers(tester), isEmpty);
    expect(await at(360, _config), phone);
    await tester.pumpWidget(const SizedBox());
    expect(await at(1000, _clip), wide);
  });

  testWidgets(
    'a block scrolled to its end that fits after a rotation starts at '
    'its start edge',
    (tester) async {
      final handle = tester.ensureSemantics();
      for (final direction in ['ltr', 'rtl']) {
        final html =
            '<div dir="$direction" style="white-space:nowrap">'
            '${List.generate(12, (i) => 'word$i').join(' ')}</div>';
        await tester.pumpWidget(const SizedBox());
        await pumpHtmlEmail(tester, html, width: 360, config: _config);
        final position = _position(_scrollers(tester).single)
          ..jumpTo(_position(_scrollers(tester).single).maxScrollExtent);
        await tester.pump();
        await pumpHtmlEmail(tester, html, width: 780, config: _config);
        expect(tester.takeException(), isNull, reason: direction);
        expect(_scrollers(tester), isEmpty);
        expect(position.pixels, 0, reason: direction);
        expect(tester.binding.hasScheduledFrame, isFalse, reason: direction);
      }
      handle.dispose();
    },
  );

  group('gestures', () {
    testWidgets('a wide block hands its edge to a pager, the text around it '
        'pages', (tester) async {
      final pages = PageController(initialPage: 1);
      addTearDown(pages.dispose);
      tester.view.physicalSize = const Size(360, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: PageView(
            controller: pages,
            children: [
              const Text('previous'),
              SingleChildScrollView(
                child: HtmlEmailView(
                  html: '${_orders('')}<p>after the table</p>',
                  config: _config.copyWith(
                    selection: const HtmlSelectionConfig(enabled: false),
                  ),
                ),
              ),
              const Text('next'),
            ],
          ),
        ),
      );
      final position = _position(_scrollers(tester).single);
      await tester.dragFrom(const Offset(300, 20), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(100));
      expect(pages.page, 1);
      position.jumpTo(0);
      await tester.dragFrom(const Offset(50, 20), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 0);
      pages.jumpToPage(1);
      await tester.pumpAndSettle();
      final text = tester.getCenter(find.textContaining('after the table'));
      await tester.dragFrom(text, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 2);
    });

    testWidgets('the wheel pans, a link inside is tapped where it is drawn', (
      tester,
    ) async {
      final taps = <String>[];
      await pumpHtmlEmail(
        tester,
        '<div style="width:600px;text-align:right">'
        '<a href="https://e.com/pay">PAYNOW</a></div>',
        width: 390,
        config: _config.copyWith(
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      final origin = tester.getTopLeft(find.byType(HtmlEmailView));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(origin + const Offset(100, 5)),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(400, 0)));
      await tester.pumpAndSettle();
      expect(_position(_scrollers(tester).single).pixels, 210);
      await tester.tapAt(origin + _word(tester, 'PAYNOW').center);
      await tester.pumpAndSettle();
      expect(taps, ['https://e.com/pay']);
    });
  });

  testWidgets('find and copy work inside a wide table of a newsletter', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await pumpHtmlEmail(
      tester,
      _newsletter(_orders('width="100%"')),
      width: 360,
      config: _config,
      controller: controller,
    );
    controller.selectAll();
    await tester.pump();
    expect(controller.selectedText, contains('2,338.20\t444.26\t2,782.46'));
    final result = await controller.find('2,782.46');
    await tester.pump();
    expect(result.matchCount, 1);
    final amount = _word(tester, '2,782.46');
    expect(amount.left, greaterThanOrEqualTo(24));
    expect(amount.right, lessThanOrEqualTo(336));
  });

  testWidgets('the focus brings a link in a wide table into view', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<table width="900"><tr><td><a href="https://e.com/a">first</a></td>'
      '<td><div style="width:700px;text-align:right">'
      '<a href="https://e.com/b">second</a></div></td></tr></table>',
      width: 360,
      config: _config.copyWith(links: HtmlLinkCallbacks(onTap: (_) {})),
    );
    expect(_word(tester, 'second').left, greaterThan(360));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_word(tester, 'second').right, lessThanOrEqualTo(360.5));
  });

  testWidgets('a wide block keeps a semantics node for each paragraph', (
    tester,
  ) async {
    List<String> nodes() {
      final labels = <String>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.label.isNotEmpty) {
          labels.add(
            '${data.label}${data.flagsCollection.isHeader ? ' (header)' : ''}',
          );
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.renderViews.first.debugSemantics!);
      return labels;
    }

    const html =
        '<div style="width:600px"><h2>Password reset</h2><p>We received a '
        'request.</p><p>Kind regards</p></div>';
    const separate = [
      'Password reset (header)',
      'We received a request.',
      'Kind regards',
    ];
    for (final width in [320.0, 700.0, 320.0]) {
      await pumpHtmlEmail(tester, html, width: width, config: _config);
      expect(_scrollers(tester), hasLength(width < 600 ? 1 : 0));
      expect(nodes(), separate, reason: '$width');
    }
  });

  for (final (name, columns) in const [('fits', 2), ('is wide', 9)]) {
    testWidgets('a long table that $name offers screen readers the rows on '
        'screen', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      String rows(int from, int to) =>
          '<table cellpadding="6">${[for (var row = from; row < to; row++) '<tr>${'<td>Row $row</td>' * columns}</tr>'].join()}</table>';
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailScrollView(
            // The first table is kept alive off screen.
            html: rows(0, 10) + rows(10, 200),
            keepAlive: HtmlSliverKeepAlive.visited,
            scrollController: controller,
            config: _config,
          ),
        ),
      );
      for (var offset = 0.0; offset < 1600; offset += 90) {
        controller.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$offset');
        // The rows in the tree, and those that are not hidden.
        final inTree = <int>{};
        final shown = <int>{};
        void visit(SemanticsNode node) {
          if (RegExp(r'^Row (\d+)$').firstMatch(node.label) case final match?) {
            final row = int.parse(match[1]!);
            inTree.add(row);
            if (!node.flagsCollection.isHidden) shown.add(row);
          }
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }

        visit(tester.binding.renderViews.first.debugSemantics!);
        final onScreen = {
          for (final paragraph in tester.renderObjectList<RenderParagraph>(
            find.byType(RichText),
          ))
            if (MatrixUtils.transformRect(
                  paragraph.getTransformTo(null),
                  Offset.zero & paragraph.size,
                )
                case final rect when rect.bottom > 0 && rect.top < 800)
              int.parse(paragraph.text.toPlainText().split(' ')[1]),
        };
        expect(shown, onScreen, reason: '$offset');
        expect(inTree.length, lessThan(60), reason: '$offset');
      }
      semantics.dispose();
    });
  }

  testWidgets('wide blocks kept alive off screen leave the semantics tree', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailScrollView(
          html:
              '<p>${'word ' * 40}</p><table><tr>${'<td>Column</td>' * 14}</tr></table>' *
              40,
          keepAlive: HtmlSliverKeepAlive.visited,
          scrollController: controller,
          config: _config,
        ),
      ),
    );
    for (final by in const [-300.0, -300.0, 300.0]) {
      await tester.fling(find.byType(HtmlEmailScrollView), Offset(0, by), 3000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(controller.offset, greaterThan(500));
    semantics.dispose();
  });

  testWidgets('a label outside its fixed-width box keeps its semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpHtmlEmail(
      tester,
      '<div style="padding:20px"><div style="position:relative;width:30px;'
      'height:20px"><div style="position:absolute;top:20px;left:0;'
      'white-space:nowrap">Long tooltip</div></div></div>',
      config: _config,
    );
    await tester.pump();
    expect(
      tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label),
      contains('Long tooltip'),
    );
    semantics.dispose();
  });

  testWidgets('a wide block that fits again keeps the semantics tree whole', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [900.0, 600.0, 900.0, 600.0]) {
      tester.view.physicalSize = Size(width, 600);
      // At 900 px the table scrolls, at 600 px the float in its cell.
      await pumpHtmlEmail(
        tester,
        '<table dir="rtl"><tr><td><div style="float:left;width:200px">one'
        '</div>two</td><td><div style="float:right;width:700px">three</div>'
        'four</td></tr></table>',
        width: width,
        config: _config,
      );
      expect(tester.takeException(), isNull);
      expect(_scrollers(tester).single.kind, switch (width) {
        900 => HtmlWideContentKind.table,
        _ => HtmlWideContentKind.block,
      });
    }
  });

  group('a sliver', () {
    Future<HtmlRenderReport> pump(
      WidgetTester tester,
      String html, {
      HtmlEmailController? controller,
      double width = 360,
    }) async {
      HtmlRenderReport? report;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: CustomScrollView(
                slivers: [
                  SliverHtmlEmail(
                    html: html,
                    controller: controller,
                    config: _config.copyWith(
                      onRenderReport: (value) => report = value,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return report!;
    }

    List<RenderBlockScrollViewport> scrollers(WidgetTester tester) => tester
        .renderObjectList<RenderBlockScrollViewport>(
          find.descendant(
            of: find.byType(HtmlBlockScroller),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is SingleChildRenderObjectWidget &&
                  widget.runtimeType.toString() == '_BlockScrollViewport',
            ),
          ),
        )
        .where((scroller) => scroller.overflows)
        .toList();

    testWidgets('splits the message into chunks and scrolls the wide ones', (
      tester,
    ) async {
      final html =
          '<p>Hello</p>${_orders('width="900"')}<p>Regards</p>'
          '<div style="width:600px"><p>wide</p><p>wrapper</p></div>';
      final report = await pump(tester, html);
      expect(report.singleChunkReason, isNull);
      expect(report.chunkCount, 4);
      expect(scrollers(tester), hasLength(2));
      expect(
        [for (final scroller in scrollers(tester)) scroller.size.width],
        [360, 360],
      );
      // In a view that holds it the wrapper is split as under clip.
      expect((await pump(tester, html, width: 700)).chunkCount, 5);
    });

    testWidgets('scrolls a line beside a block like the view', (tester) async {
      for (final html in [
        '<div style="white-space:nowrap">${'line ' * 20}<p>x</p></div>',
        '<div style="width:180px;min-width:420px">text<p>x</p></div>',
      ]) {
        await pump(tester, html);
        final sizes = [
          for (final scroller in scrollers(tester))
            (scroller.size.width, scroller.wideContentRect!.width),
        ];
        expect(sizes, hasLength(1), reason: html);
        await pumpHtmlEmail(tester, html, width: 360, config: _config);
        expect([
          for (final scroller in _scrollers(tester))
            (scroller.size.width, scroller.wideContentRect!.width),
        ], sizes);
      }
    });

    testWidgets('places a narrow right-to-left block like the view', (
      tester,
    ) async {
      const html =
          '<div dir="rtl" style="width:180px;padding:4px"><p>first</p>'
          '<p>second</p></div>';
      Rect word() => tester.getRect(find.text('first', findRichText: true));
      await pump(tester, html);
      final rect = word();
      await pumpHtmlEmail(tester, html, width: 360, config: _config);
      // At the left edge of its left-to-right container.
      expect(word().right, lessThanOrEqualTo(188));
      expect(rect, word());
    });

    testWidgets('finds a match in a wide table', (tester) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await pump(
        tester,
        '<p>Hello</p>${_orders('width="100%"')}<p>Regards</p>',
        controller: controller,
      );
      await controller.find('2,782.46');
      await tester.pumpAndSettle();
      expect(_position(scrollers(tester).single).pixels, greaterThan(100));
    });
  });

  testWidgets('a zoomed message pans its wide table first', (tester) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: HtmlEmailView(
                html: '<p>Hello</p>${_orders('width="900"')}',
                zoomController: zoom,
                config: _config.copyWith(
                  zoom: const HtmlZoomConfig(),
                  selection: const HtmlSelectionConfig(enabled: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final scroller = _scrollers(tester).single;
    expect(scroller.size.width, 360);
    expect(_broken(tester), isEmpty);
    await zoom.zoomTo(2);
    await tester.pumpAndSettle();
    await tester.dragFrom(
      scroller.localToGlobal(const Offset(150, 20)),
      const Offset(-200, 0),
    );
    await tester.pumpAndSettle();
    expect(_position(scroller).pixels, greaterThan(50));
    expect(zoom.offsetX, 0);
  });

  testWidgets('a capture shows the message at the width of the view', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final box = await pumpHtmlEmail(
      tester,
      '<div style="width:600px;height:20px;background:#ff0000">wide</div>'
      '<p>${_orders('width="900"')}</p>',
      width: 360,
      config: _config,
      controller: controller,
    );
    // The controller hears of the layout after the frame.
    await tester.pump();
    final images = await tester.runAsync(
      () => controller.captureImages(pixelRatio: 1),
    );
    expect(images, hasLength(1));
    expect(images!.single.width, 360);
    expect(images.single.height, box.size.height.ceil());
    images.single.dispose();
  });

  testWidgets('a wide table in a box of a fixed height is found', (
    tester,
  ) async {
    // The fixed height keeps a change in the box from laying its parents
    // out again.
    await pumpHtmlEmail(
      tester,
      '<div style="display:inline-block;width:300px;vertical-align:top">'
      '<div style="height:100px"><div style="height:100%">'
      '<table style="min-width:500px"><tr><td>x</td>'
      '<td style="min-width:100px">'
      '<div style="display:inline-block;width:300px;vertical-align:top">'
      'word https://example.com/${'a' * 60} verylongwordwithoutspacesatall'
      '</div> z</td></tr></table></div></div></div> z',
      width: 320,
    );
    expect(tester.takeException(), isNull);
    expect(_unreachable(tester), isEmpty);
  });

  testWidgets('a wide line in a box of a fixed height takes a text size', (
    tester,
  ) async {
    // The box is a relayout boundary: what changed in it would be laid out
    // after the view looked for the blocks it cuts off.
    for (final textScale in [1.0, 1.3, 1.0]) {
      await pumpHtmlEmail(
        tester,
        '<blockquote style="max-height:0"><span style="white-space:nowrap">'
        'Donaudampfschifffahrtsgesellschaft W</span></blockquote>After',
        width: 412,
        textScale: textScale,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a list that scrolled in its column fits a wider view', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final width in [320.0, 700.0, 320.0]) {
      await pumpHtmlEmail(
        tester,
        '<table style="max-width:300px"><tr><td>x</td><td><ul><li>word '
        'https://example.com/${'a' * 60} verylongwordwithoutspacesatall'
        '</li></ul></td></tr></table>',
        width: width,
      );
      expect(tester.takeException(), isNull);
      expect(_scrollers(tester), hasLength(width == 320 ? 1 : 0));
    }
    semantics.dispose();
  });

  testWidgets('a wide table built anew in a wider view is not kept', (
    tester,
  ) async {
    for (final width in [320.0, 700.0, 320.0]) {
      await pumpHtmlEmail(
        tester,
        '<span style="display:inline-block;padding:2px"><table width=600><tr>'
        '<td>word https://example.com/${'a' * 60} verylongwordwithoutspaces'
        '</td></tr></table></span><table align=left><tr><td>side</td></tr>'
        '</table>',
        width: width,
      );
      expect(tester.takeException(), isNull);
    }
  });

  group('the layout does not depend on what was shown before', () {
    /// Where every word and every scrolling block lies.
    List<String> shown(WidgetTester tester) {
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      String text(Rect rect) => [
        for (final side in [rect.left, rect.top, rect.right, rect.bottom])
          side.toStringAsFixed(2),
      ].join(',');
      return [
        for (final (word, rect, _) in _words(tester)) '$word ${text(rect)}',
        for (final scroller in _scrollers(tester))
          '${scroller.kind.name} '
              '${text((scroller.localToGlobal(Offset.zero) - view) & scroller.size)}'
              ' of ${scroller.wideContentRect!.width.toStringAsFixed(2)}',
      ];
    }

    const nowrap = 'white-space:nowrap';
    for (final (name, html, steps) in [
      (
        'a table narrowed at a larger text scale',
        '<div style="width:150px"><table><tr><td>Link</td>'
            '<td>https://example.com/a/long/path</td></tr></table></div>',
        [(375.0, 1.0), (375.0, 1.7), (375.0, 1.0)],
      ),
      (
        'a line that reaches out of a float',
        '<blockquote dir="rtl" style="float:right;width:120px">'
            '<span style="$nowrap">https://example.com/a/long/path?q=query'
            '</span></blockquote>',
        [(375.0, 1.0), (375.0, 1.7), (375.0, 1.0)],
      ),
      (
        'a wide line in a box of a fixed height',
        '<div style="padding:10px;width:340px;height:120px">First '
            '<span style="$nowrap">unbreakablelongword and four more words'
            '</span></div><p>x</p>',
        [(375.0, 1.0), (375.0, 1.6), (375.0, 1.0), (375.0, 1.6)],
      ),
      (
        'flex items with a padding in percent',
        '<div style="display:flex">'
            '<div style="padding:5%">unbreakablelongwordhere</div>'
            '<div style="flex:0 0 200px">x</div></div>',
        [(600.0, 0.85), (360.0, 1.0)],
      ),
      (
        'a long word of a flex container that a wide view showed whole',
        '<div style="display:flex;width:300px">${'extraordinarily' * 4}</div>',
        [(800.0, 1.7), (375.0, 1.7)],
      ),
    ]) {
      testWidgets(name, (tester) async {
        Future<List<String>> after(List<(double, double)> steps) async {
          await tester.pumpWidget(const SizedBox());
          for (final (width, scale) in steps) {
            await pumpHtmlEmail(
              tester,
              html,
              width: width,
              textScale: scale,
              config: _config,
            );
            expect(tester.takeException(), isNull, reason: '$width $scale');
            // What only changed in a box of a fixed height is judged in the
            // next frame.
            await tester.pump();
          }
          expect(tester.binding.hasScheduledFrame, isFalse);
          return shown(tester);
        }

        tester.view.physicalSize = const Size(1000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        expect(await after(steps), await after([steps.last]));
      });
    }

    testWidgets('in a box of a fixed size, from the first frame on', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      HtmlRenderReport? report;
      final config = _config.copyWith(onRenderReport: (r) => report = r);
      const html = '<div style="width:100px;height:120px">longerwordhere</div>';
      // At the larger text size the word is wider than the box; the view
      // shows it whole.
      for (final (width, scale) in [(375.0, 0.8), (800.0, 1.6), (375.0, 1.5)]) {
        await pumpHtmlEmail(
          tester,
          html,
          width: width,
          textScale: scale,
          config: config,
        );
        expect(_scrollers(tester), isEmpty, reason: '$width $scale');
        if (scale > 1) {
          expect(_word(tester, 'longerwordhere').width, greaterThan(130));
        }
        expect(report!.layoutWidth, width);
        expect(report!.wideContent, isEmpty, reason: '$width $scale');
      }
    });

    testWidgets('nor on the width tried for the fallback gutters', (
      tester,
    ) async {
      // The text beside the float is built anew at the narrower width, in a
      // box of a fixed height, before the view looks at the table in it.
      await pumpHtmlEmail(
        tester,
        '<div><table align="left" dir="rtl"><tr><td style="width:100px;'
        'margin:5%"></td></tr></table>'
        '<div style="width:340px;margin:0 -200px" dir="rtl">'
        '<blockquote style="height:20px"><table width="50%" '
        'style="width:300px;height:20px;display:inline-table"><tr>'
        '<td width="20">1.234,50</td><td colspan="2"><p>1.234,50 569</p></td>'
        '<td>570 1.234,50 unbreakablelongwordhere572</td></tr></table>'
        '</blockquote></div></div>',
        width: 412,
        textScale: 1.6,
        config: _config.copyWith(fallbackHorizontalPadding: 16),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('nor on how far a block around it is scrolled', (tester) async {
      const html =
          '<div style="width:900px"><p>text</p><div style="margin-left:500px;'
          'width:200px"><span style="$nowrap">a line that is longer than its '
          'narrow box</span></div></div>';
      await pumpHtmlEmail(tester, html, width: 360, config: _config);
      final before = _scrollers(tester);
      // The outer block shows all of the line.
      expect(before.single.size.width, 360);
      _position(before.single).jumpTo(540);
      await pumpHtmlEmail(
        tester,
        html,
        width: 360,
        textScale: 1.01,
        config: _config,
      );
      expect(_scrollers(tester), before);
      expect(_position(before.single).pixels, 540);
    });

    testWidgets('and right-to-left content stays at its right edge', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Each extent is a rounding error away from where the content was moved
      // to at the last one.
      for (final (width, scale) in [
        (414.0, 1.7),
        (800.0, 0.85),
        (375.0, 0.85),
      ]) {
        await pumpHtmlEmail(
          tester,
          '<div dir="rtl"><table><tr><td><span style="font-size:22px">'
          'unbreakablelongwordhere65</span></td>'
          '<td nowrap>longerwordhere66 и67 1.234,50</td></tr>'
          '<tr><td></td><td></td><td style="padding:5%">'
          '<span style="font-size:30px">Total107</span></td><td>alpha108</td>'
          '<td>и109</td><td><table><tr><td>и117 漢字123 be125 '
          'unbreakablelongwordhere127</td></tr></table></td>'
          '<td><b>и133 Total134</b></td></tr></table></div>',
          width: width,
          textScale: scale,
          config: _config,
        );
        final position = _position(_scrollers(tester).single);
        expect(
          position.pixels,
          moreOrLessEquals(position.maxScrollExtent),
          reason: '$width',
        );
      }
    });

    testWidgets('and a block in a table that narrows keeps its place', (
      tester,
    ) async {
      // Before the table narrows its cells are wide enough for the line.
      final html =
          '<table><tr><td><p>${'word ' * 8}</p></td>'
          '<td style="$nowrap">${'line ' * 20}</td></tr></table>';
      await pumpHtmlEmail(tester, html, width: 360, config: _config);
      final position = _position(_scrollers(tester).last)..jumpTo(40);
      final drag = position.drag(DragStartDetails(), () {});
      await pumpHtmlEmail(
        tester,
        html,
        width: 360,
        textScale: 1.01,
        config: _config,
      );
      expect(_position(_scrollers(tester).last), position);
      expect(position.pixels, 40);
      drag.update(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: const Offset(-20, 0),
          primaryDelta: -20,
        ),
      );
      expect(position.pixels, 60);
      drag.cancel();
    });
  });

  group('everything can be reached', () {
    const line =
        'a line that does not wrap although it is longer than the view';
    for (final (name, html) in [
      (
        'a line in the only column of a table in a narrow box',
        '<div style="width:100px"><table><tr><td nowrap>$line</td></tr>'
            '</table></div>',
      ),
      (
        'the items beside a line in a flex container',
        '<div style="display:flex"><span style="white-space:nowrap">'
            'unbreakablelongwordhere7 unbreakablelongwordhere8</span>'
            'longerwordhere26and29Total31</div>',
      ),
      (
        'a line beside an item of a fixed width in a flex container',
        '<div style="display:flex"><div style="flex:0 0 300px">x</div>'
            '<div style="white-space:nowrap">$line</div></div>',
      ),
    ]) {
      testWidgets(name, (tester) async {
        await pumpHtmlEmail(tester, html, width: 340, config: _config);
        expect(_scrollers(tester), isNotEmpty);
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        )) {
          RenderObject? node = paragraph;
          while (node != null &&
              !(node is RenderBlockScrollViewport && node.overflows)) {
            node = node.parent;
          }
          final content = node is RenderBlockScrollViewport
              ? node.child!
              : tester.renderObject<RenderBox>(find.byType(HtmlEmailView));
          final right = paragraph.localToGlobal(
            Offset(paragraph.textSize.width, 0),
            ancestor: content,
          );
          expect(right.dx, lessThanOrEqualTo(content.size.width + 0.01));
        }
      });
    }

    testWidgets('a narrow table grows for a line before the line scrolls', (
      tester,
    ) async {
      await pumpHtmlEmail(
        tester,
        '<table width="180"><tr><td><span style="white-space:nowrap">$line'
        '</span></td></tr></table>',
        width: 340,
        config: _config,
      );
      expect(_scrollers(tester).single.size.width, greaterThan(330));
    });

    testWidgets('a line in an inline-block at a larger text scale', (
      tester,
    ) async {
      for (final scale in [1.0, 2.0]) {
        await pumpHtmlEmail(
          tester,
          '<table><tr><td><div style="display:inline-block">'
          '<p style="white-space:nowrap">$line</p></div></td></tr></table>',
          width: 340,
          textScale: scale,
          config: _config,
        );
        // The end of the line is only shown when its box lies in the view.
        final box = _scrollers(tester).single;
        final shown = MatrixUtils.transformRect(
          box.getTransformTo(tester.renderObject(find.byType(HtmlEmailView))),
          Offset.zero & box.size,
        );
        expect(shown.right, inInclusiveRange(300, 340), reason: '$scale');
      }
    });

    testWidgets('a wrapper with max-width:100% fits with its padding', (
      tester,
    ) async {
      final html =
          '<div style="width:600px;max-width:100%;padding:20px">'
          '${'word ' * 40}</div>';
      await pumpHtmlEmail(tester, html, width: 340, config: _config);
      expect(_scrollers(tester), isEmpty);
      final words = _words(tester);
      expect(
        words.map((word) => word.$2.right).reduce(math.max),
        lessThanOrEqualTo(320),
      );
      expect(words.first.$2.left, 20);
    });
  });

  testWidgets('many wide blocks take linear time', (tester) async {
    Future<HtmlPerfSample> sample(int count) =>
        measure('wide blocks', 'layout', count, () async {
          final stopwatch = Stopwatch()..start();
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailView(
                key: UniqueKey(),
                html: '<pre>${'code ' * 14}</pre>' * count,
                config: _config,
              ),
            ),
          );
          return stopwatch.elapsed;
        }, runs: 3);

    final small = await sample(500);
    final large = await sample(2000);
    expectScalesLinearly(small, large, sizeRatio: 4, slack: 2);
  }, tags: [perfTag]);

  testWidgets('a message without wide content builds no scroll position', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      _newsletter('<p>Read on.</p>'),
      width: 360,
      config: _config,
    );
    for (final scroller in tester.renderObjectList<RenderBlockScrollViewport>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(HtmlBlockScroller),
      ),
    )) {
      expect(scroller.offset, isNot(isA<ScrollPosition>()));
    }
    // Single-column layout tables need no scroller at all.
    expect(find.byType(CssTable), findsNWidgets(3));
    expect(find.byType(HtmlBlockScroller), findsOneWidget);
  });

  testWidgets('another message starts at its start edge', (tester) async {
    String table(String cell, [String direction = 'ltr']) =>
        '<table dir="$direction"><tr>${'<td>$cell</td>' * 12}</tr></table>';
    Future<ScrollPosition> show(
      String html, {
      HtmlRenderConfig config = _config,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final viewport = tester.allRenderObjects
          .whereType<RenderBlockScrollViewport>()
          .first;
      return viewport.offset as ScrollPosition;
    }

    (await show(table('1234567890'))).jumpTo(150);
    // The same message keeps its place.
    final kept = await show(
      table('1234567890'),
      config: _config.copyWith(baseFontSize: 15),
    );
    expect(kept.pixels, 150);
    expect((await show(table('9876543210'))).pixels, 0);
    final rtl = await show(table('1234567890', 'rtl'));
    expect(rtl.pixels, rtl.maxScrollExtent);
    expect(rtl.maxScrollExtent, greaterThan(0));
    expect((await show(table('9876543210'))).pixels, 0);
    expect(tester.takeException(), isNull);
  });
}
