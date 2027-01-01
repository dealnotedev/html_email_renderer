// Where a box narrower than its line sits. CSS `text-align` aligns inline
// content only, so it never moves a block box; the legacy alignment of the
// containing block (`<center>`, the `align` attribute, Chrome's
// `text-align:-webkit-center`) and auto margins do, for every kind of
// width. Inline-level boxes follow the `text-align` of their line. The
// expected left edges and widths are Chrome's, in a 400px wide message.

import 'package:flutter/rendering.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hosts.dart';

const _box = 'background:#cc0000';
const _color = Color(0xffcc0000);

/// The rects of the red boxes of [html] in the message, in document order.
Future<List<Rect>> _boxes(WidgetTester tester, String html) async {
  await pumpHtmlEmail(
    tester,
    '<!DOCTYPE html><body style="margin:0">$html</body>',
    config: const HtmlRenderConfig(
      // Blocks wider than the view keep their size.
      overflow: HtmlOverflowStrategy.clip,
      selection: HtmlSelectionConfig(enabled: false),
    ),
  );
  expect(tester.takeException(), isNull);
  final origin = tester.getTopLeft(find.byType(HtmlEmailView));
  final boxes = <Rect>[];
  void visit(RenderObject object) {
    if (object case RenderDecoratedBox(
      :final BoxDecoration decoration,
    ) when decoration.color == _color) {
      boxes.add(
        MatrixUtils.transformRect(
          object.getTransformTo(null),
          Offset.zero & object.size,
        ).shift(-origin),
      );
    }
    object.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(HtmlEmailView)));
  return boxes;
}

String _cell(String attributes, String content) =>
    '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
    '<td $attributes>$content</td></tr></table>';

String _div(String style, [String attributes = '']) =>
    '<div $attributes style="$style;$_box">x</div>';

void main() {
  void places(String name, String html, double left, double width) {
    testWidgets(name, (tester) async {
      final boxes = await _boxes(tester, html);
      expect(boxes, hasLength(1));
      expect(boxes.single.left, moreOrLessEquals(left, epsilon: 0.5));
      expect(boxes.single.width, moreOrLessEquals(width, epsilon: 0.5));
    });
  }

  group('CSS text-align does not move', () {
    for (final (name, html) in [
      ('a block with its own', _div('width:200px;text-align:center')),
      ('a block with its own right', _div('width:200px;text-align:right')),
      (
        'a block that inherits it',
        '<div style="text-align:center">${_div('width:200px')}</div>',
      ),
      (
        'a percent block that inherits it',
        '<div style="text-align:right">${_div('width:50%')}</div>',
      ),
      (
        'a block in a table cell',
        _cell('style="text-align:center"', _div('width:200px')),
      ),
      ('a block with its own align', _div('width:200px', 'align="center"')),
      (
        'a block in a wrapper that resets a <center>',
        '<center><div style="text-align:left">${_div('width:200px')}</div>'
            '</center>',
      ),
      (
        'a block in a wrapper that centres its text in a <center>',
        '<center><div style="text-align:center">${_div('width:200px')}</div>'
            '</center>',
      ),
      (
        // Only div, p and the table parts map `align` to the alignment
        // of blocks.
        'a block in a section with align',
        '<section align="center">${_div('width:200px')}</section>',
      ),
      (
        'a block in a <center> through a table',
        '<center>${_cell('', _div('width:200px'))}</center>',
      ),
      (
        'a table in a wrapper that resets a <center>',
        '<center><div style="text-align:left"><table width="200" '
            'cellpadding="0" cellspacing="0" style="$_box"><tr><td>x</td>'
            '</tr></table></div></center>',
      ),
    ]) {
      places(name, html, 0, 200);
    }

    places(
      'a block with a left margin',
      _div('width:200px;margin-left:20px;text-align:center'),
      20,
      200,
    );
  });

  group('max-width alone does not centre', () {
    places('a block', _div('max-width:300px'), 0, 300);
    places('a block in a cell', _cell('', _div('max-width:300px')), 0, 300);
    places('a full-width block', _div('width:100%;max-width:300px'), 0, 300);
    places(
      'but auto margins do',
      _div('max-width:300px;margin:0 auto'),
      50,
      300,
    );
  });

  group('legacy alignment moves a block', () {
    for (final (width, style) in [
      (200.0, 'width:200px'),
      (320.0, 'width:80%'),
      (200.0, 'width:80%;max-width:200px'),
      (300.0, 'width:100%;max-width:300px'),
      (300.0, 'max-width:300px'),
      (300.0, 'width:calc(100% - 100px)'),
      (300.0, 'max-width:calc(100% - 100px)'),
      (200.0, 'width:200px;text-align:left'),
      (320.0, 'width:80%;text-align:right'),
    ]) {
      final free = 400 - width;
      final box = _div(style);
      places('$style in <center>', '<center>$box</center>', free / 2, width);
      places(
        '$style in <div align=right>',
        '<div align="right">$box</div>',
        free,
        width,
      );
      places(
        '$style in a wrapper in a centred cell',
        _cell('align="center"', '<div><div>$box</div></div>'),
        free / 2,
        width,
      );
    }

    for (final keyword in ['inherit', 'unset']) {
      final wrapper =
          '<div style="text-align:$keyword">${_div('width:200px')}</div>';
      places(
        'in a wrapper with text-align:$keyword',
        '<center>$wrapper</center>',
        100,
        200,
      );
      places(
        'in a wrapper with text-align:$keyword in a cell',
        _cell('align="right"', wrapper),
        200,
        200,
      );
    }
    places(
      'in a wrapper with all:unset',
      '<center><div style="all:unset;display:block">${_div('width:200px')}'
          '</div></center>',
      100,
      200,
    );
    places(
      'but not in a cell of a table with text-align:inherit',
      '<center><table width="100%" cellpadding="0" cellspacing="0" '
          'style="text-align:inherit"><tr><td>${_div('width:200px')}</td></tr>'
          '</table></center>',
      0,
      200,
    );
    places(
      'in the row of its cell',
      '<table width="100%" cellpadding="0" cellspacing="0">'
          '<tr align="center"><td>${_div('width:50%')}</td></tr></table>',
      100,
      200,
    );
    places(
      'that is a flex container',
      '<center><div style="display:flex;width:50%;$_box"><span>x</span></div>'
          '</center>',
      100,
      200,
    );
    places(
      'that is a CSS table',
      '<center><div style="display:table;width:200px;$_box">'
          '<div style="display:table-cell">x</div></div></center>',
      100,
      200,
    );
    places(
      'that is a list item',
      '<center><ul style="margin:0;padding:0">'
          '<li style="width:50%;$_box">x</li></ul></center>',
      100,
      200,
    );
    places(
      'that is a rule without auto margins',
      '<center><hr style="width:50%;height:10px;border:0;margin:0;$_box">'
          '</center>',
      100,
      200,
    );
    places(
      'but auto margins win',
      '<center>${_div('width:80%;margin-left:auto')}</center>',
      80,
      320,
    );
  });

  group('a block wider than its container starts at its start edge', () {
    places('width:120%', '<center>${_div('width:120%')}</center>', 0, 480);
    places(
      'width:calc(100% + 40px)',
      '<center>${_div('width:calc(100% + 40px)')}</center>',
      0,
      440,
    );
    places(
      'width:calc(100% + 40px) right to left',
      '<div dir="rtl">${_div('width:calc(100% + 40px)')}</div>',
      -40,
      440,
    );
  });

  group('legacy alignment does not move', () {
    places(
      'a grid item',
      '<center><div style="display:grid;grid-template-columns:1fr 1fr">'
          '${_div('width:50px')}<div>y</div></div></center>',
      0,
      50,
    );
    places(
      'a flex item',
      '<center><div style="display:flex">${_div('width:100px')}</div>'
          '</center>',
      0,
      100,
    );
    places(
      'a float',
      '<center>${_div('float:left;width:50%')}</center>',
      0,
      200,
    );
    places(
      'an absolutely positioned box',
      '<center><div style="position:relative;height:50px">'
          '${_div('position:absolute;width:100px')}</div></center>',
      0,
      100,
    );
  });

  group('right to left, a block starts at the right edge', () {
    for (final (width, style) in [
      (200.0, 'width:200px'),
      (200.0, 'width:50%'),
      (200.0, 'max-width:200px'),
      (200.0, 'width:100%;max-width:200px'),
      (300.0, 'width:calc(100% - 100px)'),
      (200.0, 'width:200px;text-align:left'),
    ]) {
      places(style, '<div dir="rtl">${_div(style)}</div>', 400 - width, width);
    }

    places(
      'with a legacy alignment',
      '<div dir="rtl" align="left">${_div('width:50%')}</div>',
      0,
      200,
    );
    places(
      'by the direction of its container, not its own',
      _div('width:50%', 'dir="rtl"'),
      0,
      200,
    );
  });

  group('an inline-block follows the text-align of its line', () {
    const link = '<a href="https://example.com" style="display:inline-block';
    for (final (width, style) in [
      (320.0, 'width:80%'),
      (280.0, 'width:100%;max-width:280px'),
      (200.0, 'width:200px'),
    ]) {
      final free = 400 - width;
      for (final (kind, button) in [
        ('a link', '$link;$style;$_box">x</a>'),
        ('a link inside text', '<b>$link;$style;$_box">x</a></b>'),
        ('a span', '<span style="display:inline-block;$style;$_box">x</span>'),
      ]) {
        places(
          '$kind, $style, centred',
          '<div style="text-align:center">$button</div>',
          free / 2,
          width,
        );
        places(
          '$kind, $style, right',
          '<div style="text-align:right">$button</div>',
          free,
          width,
        );
        places(
          '$kind, $style, in a centred cell',
          _cell('style="text-align:center"', button),
          free / 2,
          width,
        );
        places(
          '$kind, $style, right to left',
          '<div dir="rtl">$button</div>',
          free,
          width,
        );
      }
    }

    String span(String style) =>
        '<span style="display:inline-block;$style;$_box">x</span>';
    for (final (name, html, left, width) in [
      (
        // A `max-width` caps the box without making it a column.
        'a px width with max-width:100%',
        span('width:200px;max-width:100%'),
        100.0,
        200.0,
      ),
      ('a capped px width', span('width:300px;max-width:50%'), 100.0, 200.0),
      (
        'a percent width with a wider min-width',
        span('width:20%;min-width:120px'),
        140.0,
        120.0,
      ),
      (
        'a full-width table with a max-width',
        '<table cellpadding="0" cellspacing="0" style="display:inline-block;'
            'width:100%;max-width:200px;$_box"><tr><td>x</td></tr></table>',
        100.0,
        200.0,
      ),
    ]) {
      places(
        '$name, centred',
        '<div style="text-align:center">$html</div>',
        left,
        width,
      );
    }

    testWidgets('and hybrid calc() columns form a centred row', (tester) async {
      // The Fab Four technique, above its 300px breakpoint.
      const column =
          '<div style="display:inline-block;min-width:120px;max-width:100%;'
          'width:calc((300px - 100%) * 300);font-size:16px;$_box">x</div>';
      final boxes = await _boxes(
        tester,
        '<div style="text-align:center;font-size:0">$column$column</div>',
      );
      expect(boxes.map((box) => (box.left, box.top, box.width)), [
        (80, boxes.first.top, 120),
        (200, boxes.first.top, 120),
      ]);
    });

    testWidgets('and adds no space below the line', (tester) async {
      await _boxes(
        tester,
        '<div style="text-align:center">$link;width:80%;padding:12px 0;$_box">'
        'x</a></div>',
      );
      final percent = tester.getSize(find.byType(HtmlEmailView)).height;
      await _boxes(
        tester,
        '<div style="text-align:center">$link;width:320px;padding:12px 0;$_box'
        '">x</a></div>',
      );
      expect(percent, tester.getSize(find.byType(HtmlEmailView)).height);
    });

    testWidgets('and shares a line that has room', (tester) async {
      final boxes = await _boxes(
        tester,
        '<div style="text-align:center;font-size:0">'
        '$link;width:30%;font-size:16px;$_box">x</a>'
        '$link;width:40%;font-size:16px;$_box">y</a></div>',
      );
      expect(boxes, hasLength(2));
      expect(boxes.first.top, boxes.last.top);
      expect(boxes.first.left, moreOrLessEquals(60, epsilon: 0.5));
      expect(boxes.last.left, moreOrLessEquals(180, epsilon: 0.5));
    });
  });
}
