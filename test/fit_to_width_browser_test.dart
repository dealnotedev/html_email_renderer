import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/widget/fit_to_width.dart';

import 'support/hosts.dart';

const _lines =
    'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod '
    'tempor incididunt ut labore et dolore magna aliqua.';
const _ellipsis = 'white-space:nowrap;overflow:hidden;text-overflow:ellipsis';
const _button =
    'display:inline-block;padding:12px 24px;background:#06c;color:#fff';
const _url = 'https://example.com/a/very/long/path/that/never/ends?x=1&y=2';
const _hash = '9f8e7d6c5b4a39281706f5e4d3c2b1a09f8e7d6c';

/// The scale of [html] in a view 375px wide. A view with a render report
/// measures every message; one without skips that when the styles alone tell
/// that the message fits.
Future<double> _scaleOf(
  WidgetTester tester,
  String html, {
  bool report = false,
  double textScale = 1,
}) async {
  await pumpHtmlEmail(
    tester,
    '<!DOCTYPE html><body style="margin:0">$html</body>',
    width: 375,
    textScale: textScale,
    config: HtmlRenderConfig(
      baseFontSize: 16,
      defaultFontFamily: 'HtmlEmailTestSans',
      fallbackFontFamily: 'HtmlEmailTestSans',
      onRenderReport: report ? (_) {} : null,
    ),
  );
  expect(tester.takeException(), isNull);
  return tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)).scale;
}

RenderParagraph _paragraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(
      find.textContaining(text, findRichText: true).last,
    );

/// How many lines [word] of the paragraph that holds it takes.
int _linesOf(WidgetTester tester, String word) {
  final paragraph = _paragraph(tester, word);
  final start = paragraph.text
      .toPlainText(includeSemanticsLabels: false)
      .indexOf(word);
  return {
    for (final box in paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + word.length),
    ))
      box.top.round(),
  }.length;
}

void main() {
  // The scales Chrome shows these messages at on a phone 375px wide.
  for (final (name, scale, html) in [
    (
      'a line cut off in a column of a fixed table layout',
      1.0,
      '<table width="100%" style="table-layout:fixed"><tr>'
          '<td style="$_ellipsis">$_lines</td><td width="80">12:30</td></tr>'
          '</table>',
    ),
    (
      'a block cut off in a column of a fixed table layout',
      1.0,
      '<table width="100%" style="table-layout:fixed"><tr>'
          '<td><div style="$_ellipsis">$_lines</div></td>'
          '<td width="80">12:30</td></tr></table>',
    ),
    (
      'a clipped line without an ellipsis in a fixed table layout',
      1.0,
      '<table width="100%" style="table-layout:fixed"><tr>'
          '<td style="white-space:nowrap;overflow:hidden">$_lines</td></tr>'
          '</table>',
    ),
    (
      'a block that ends in an ellipsis',
      1.0,
      '<div style="$_ellipsis">$_lines</div>',
    ),
    (
      'such a line in a table that grows with it',
      0.5,
      '<table width="100%"><tr><td style="$_ellipsis">$_lines</td></tr>'
          '</table>',
    ),
    (
      'buttons side by side',
      0.805,
      '<table width="100%"><tr>'
          '${'<td><a href="https://example.com/" style="$_button">Category number 1</a></td>' * 4}'
          '</tr></table>',
    ),
    (
      'a button beside a line that does not wrap',
      1.0,
      '<table width="100%"><tr><td style="white-space:nowrap">Reference '
          'number of the transfer</td><td><a href="https://example.com/" '
          'style="$_button">View the order now</a></td></tr></table>',
    ),
    (
      'a wide version hidden by max-height',
      1.0,
      '<div style="max-height:0;overflow:hidden"><table width="640"><tr><td>'
          '$_lines</td></tr></table></div><p>$_lines</p>',
    ),
    (
      'a visible box with a width in an invisible one',
      0.586,
      '<div style="visibility:hidden;height:0"><div style="width:640px;'
          'visibility:visible">$_lines</div></div><p>$_lines</p>',
    ),
    (
      'a box capped below its container',
      1.0,
      '<div style="width:600px;max-width:calc(100% - 20px)">$_lines</div>',
    ),
    (
      'an inline block that follows its line',
      1.0,
      '<div style="display:inline-block;width:500px;max-width:100%">$_lines'
          '</div>',
    ),
    (
      'an inline block capped below its line',
      1.0,
      '<div style="display:inline-block;width:500px;max-width:95%">$_lines'
          '</div>',
    ),
    (
      'a button that follows its container',
      1.0,
      '<div style="padding:0 60px"><a href="https://example.com/" '
          'style="$_button;width:300px;max-width:100%;box-sizing:border-box">'
          'Accept</a></div>',
    ),
    (
      'a box with margins that follows its container',
      0.862,
      '<div style="width:600px;max-width:100%;margin:0 30px">$_lines</div>',
    ),
    (
      'a cell with the nowrap attribute',
      0.5,
      '<table><tr><td nowrap>$_lines</td></tr></table>',
    ),
    (
      'pictures in a line that does not wrap',
      0.625,
      '<div style="white-space:nowrap">'
          '${'<img src="" width="150" height="50" alt="">' * 4}</div>',
    ),
  ]) {
    testWidgets('$name: the scale of a browser', (tester) async {
      expect(await _scaleOf(tester, html), closeTo(scale, 0.02));
      await tester.pumpWidget(const SizedBox());
      expect(await _scaleOf(tester, html, report: true), closeTo(scale, 0.02));
    });
  }

  // These stick out of the view: whether a report asks for the width does
  // not change that they are shown whole.
  for (final (name, html) in [
    (
      'padding outside the width of a box that follows its container',
      '<div style="width:600px;max-width:100%;padding:0 30px">$_lines</div>',
    ),
    (
      'padding outside a width capped at 95%',
      '<div style="width:600px;max-width:95%;padding:0 30px">$_lines</div>',
    ),
    (
      'the margins of a table as wide as its container',
      '<table style="width:100%;margin:0 30px"><tr><td>$_lines</td></tr>'
          '</table>',
    ),
    (
      'a full-width band in a narrow column',
      '<table width="100%"><tr><td width="50%">Side text</td><td><div '
          'style="margin:0 calc(50% - 50vw);padding:6px">$_lines</div></td>'
          '</tr></table>',
    ),
    (
      'visible text in an invisible box',
      '<div style="visibility:hidden"><div style="visibility:visible;'
          'width:640px">$_lines</div></div>',
    ),
  ]) {
    testWidgets('$name is not cut off', (tester) async {
      final scale = await _scaleOf(tester, html);
      expect(scale, lessThan(1));
      final text = tester.renderObject<RenderBox>(
        find.textContaining('Lorem', findRichText: true).last,
      );
      expect(
        MatrixUtils.transformRect(
          text.getTransformTo(null),
          Offset.zero & text.size,
        ).right,
        lessThanOrEqualTo(375.5),
      );
      await tester.pumpWidget(const SizedBox());
      expect(await _scaleOf(tester, html, report: true), closeTo(scale, 0.001));
    });
  }

  for (final (name, style, label) in [
    ('word-break', 'word-break:break-word', 'Unsubscribe'),
    ('word-wrap', 'word-wrap:break-word', 'Benutzerkontoeinstellungen'),
  ]) {
    testWidgets('$name does not break the label of a button', (tester) async {
      await _scaleOf(
        tester,
        '<table width="100%" style="$style"><tr><td>$_lines $_lines</td><td>'
        '<a href="https://example.com/" style="$_button">$label</a></td></tr>'
        '</table>',
      );
      expect(_linesOf(tester, label), 1);
    });
  }

  testWidgets('a part of a hidden box that is visible again is not cut off', (
    tester,
  ) async {
    const visible = 'visibility:visible;white-space:nowrap';
    for (final html in [
      '<div style="visibility:hidden"><p style="$visible">$_lines</p></div>',
      '<div style="visibility:hidden"><table><tr><td style="$visible">$_lines'
          '</td></tr></table></div>',
      '<div style="visibility:hidden;white-space:nowrap">Hidden '
          '<span style="visibility:visible">$_lines</span></div>',
    ]) {
      await tester.pumpWidget(const SizedBox());
      expect(await _scaleOf(tester, html), lessThan(0.9), reason: html);
    }
    // All of it is hidden.
    await tester.pumpWidget(const SizedBox());
    expect(
      await _scaleOf(
        tester,
        '<div style="visibility:hidden;white-space:nowrap">$_lines</div>A',
      ),
      1,
    );
  });

  testWidgets('a long token keeps some letters on a line', (tester) async {
    // The first column leaves the others 45px.
    await _scaleOf(
      tester,
      '<table width="100%" style="word-wrap:break-word"><tr>'
      '<td><div style="width:330px">Short text</div></td><td>$_hash</td>'
      '<td>$_url</td></tr></table>',
    );
    expect(_linesOf(tester, _hash), lessThanOrEqualTo(8));
    expect(_linesOf(tester, _url), lessThanOrEqualTo(14));
  });

  for (final (name, html) in [
    ('box', '<div style="width:100%;min-width:600px">$_lines $_lines</div>'),
    (
      'box of its container',
      '<div style="max-width:100%;min-width:600px">$_lines $_lines</div>',
    ),
    (
      'table',
      '<table cellpadding="0" cellspacing="0" style="width:100%;min-width:'
          '600px"><tr><td>$_lines $_lines</td></tr></table>',
    ),
    (
      'cell',
      '<table width="100%" cellpadding="0" cellspacing="0"><tr><td '
          'style="min-width:600px">$_lines $_lines</td></tr></table>',
    ),
  ]) {
    testWidgets('large text does not cut off a $name with a min-width', (
      tester,
    ) async {
      expect(await _scaleOf(tester, html), closeTo(0.625, 0.01));
      await tester.pumpWidget(const SizedBox());
      expect(await _scaleOf(tester, html, textScale: 2), closeTo(0.625, 0.01));
    });
  }

  testWidgets('float:none keeps aligned inline tables in their order', (
    tester,
  ) async {
    // The social links of MJML.
    String icon(String name) =>
        '<table align="right" cellpadding="0" cellspacing="0" style="float:'
        'none;display:inline-table"><tr><td style="padding-left:12px">$name'
        '</td></tr></table>';
    await _scaleOf(
      tester,
      '<div style="text-align:right">${icon('One')}${icon('Two')}'
      '${icon('Three')}</div>',
    );
    double left(String text) => tester
        .getTopLeft(find.textContaining(text, findRichText: true).last)
        .dx;
    expect(left('Two') - left('One'), greaterThan(12));
    expect(left('Three') - left('Two'), greaterThan(12));
  });
}
