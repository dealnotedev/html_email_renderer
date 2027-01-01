import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/builder/predicates.dart';
import 'package:html_email_renderer/src/rendering/layout/paragraph_min_width.dart';
import 'package:html_email_renderer/src/widget/fit_to_width.dart';

import 'support/hosts.dart';
import 'support/html_geometry.dart';

String _cells(String cell, int count) =>
    '<table cellpadding="0" cellspacing="0"><tr>${cell * count}</tr></table>';

const _icon = '<img src="cid:x" width="40" height="40">';
const _picture = '<img src="cid:x" width="500" height="60">';

/// Messages whose width the estimate once took for less than it is.
final _messages = <String, String>{
  'Word table: padding beside the cell width':
      '<table style="border-collapse:collapse"><tr>'
      '${'<td width="100" style="width:75pt;padding:0cm 5.4pt;border:solid '
              'windowtext 1.0pt">Sum</td>' * 3}</tr></table>',
  'cells with borders of their own': _cells(
    '<td style="width:130px;border:10px solid red">a</td>',
    2,
  ),
  'a fixed cell over two columns':
      '<table><tr><td width="50">a</td><td width="50">b</td>'
      '<td width="100">c</td></tr>'
      '<tr><td colspan="2" width="200">a</td><td>c</td></tr></table>',
  'icons in cells': _cells('<td style="padding:0 8px">$_icon</td>', 6),
  'nowrap cells': _cells('<td nowrap>12 345,00 USD total</td>', 2),
  'a picture beside text in a nowrap cell': _cells(
    '<td nowrap><img src="cid:x" width="180" height="20"> Text</td>',
    1,
  ),
  'pictures in a nowrap line':
      '<div style="white-space:nowrap">$_icon$_icon$_icon$_icon$_icon$_icon'
      '$_icon$_icon</div>',
  'a picture with a min-width':
      '<img src="cid:x" style="width:300px;min-width:300px">',
  'the label of a button':
      '<a href="https://example.com" style="display:inline-block;'
      'padding:12px 30px;background:#06c">View the details of your order</a>',
  'padding at the end of an inline box':
      '<div style="padding:0 20px"><span style="padding:0 70px">'
      'Go incomprehensible</span></div>',
  'tabs': '<pre style="font-family:$_font">\t\t\tif (x)</pre>',
  'word spacing in a nowrap line':
      '<div style="white-space:nowrap;word-spacing:30px">a b c d e f g</div>',
  'a wbr in a nowrap line':
      '<div style="white-space:nowrap">aaaaaaaaaaaa<wbr>bbbbbbbbbbbbb<wbr>'
      'cccccccccc</div>',
  'wide letters': '<b style="font-size:24px">MWMWMWMWMWMW</b>',
  'capitals of text-transform':
      '<b style="font-size:20px;text-transform:uppercase">mwmwmwmwmwmwm</b>',
  'sharp s': '<p style="text-transform:uppercase">ßßßßßßßßßßßßßßßß</p>',
  'a nowrap line of ideographs':
      '<div style="white-space:nowrap;font-family:FlutterTest">'
      '東京都千代田区丸の内一丁目二番三号</div>',
  'ideographs of keep-all':
      '<div style="word-break:keep-all">東京都千代田区丸の内一丁目二番三号</div>',
  'words that no-break spaces join':
      '<p>Sum&nbsp;1&nbsp;000&nbsp;000&nbsp;USD&nbsp;50%&nbsp;more</p>',
  'words that a joiner and a no-break space join':
      '<div style="padding:0 20px"><p>Incomprehensible&zwnj;&nbsp;incomprehensible</p>'
      '</div>',
  'margins outside a calc() of the full width':
      '<div style="width:calc(100% - 20px);margin:0 20px">Text</div>',
  'a hanging indent of right-to-left text':
      '<p dir="rtl" style="margin-left:72pt;text-indent:-18pt">1. Text</p>',
  'a wrapping box in a nowrap cell':
      '<table><tr><td nowrap><span style="display:inline-block;'
      'white-space:normal">Words that stay on one line</span></td></tr>'
      '</table>',
  'margins inside a share of the width':
      '<div style="padding:10px;margin:0 16px;width:33%">'
      '<p style="min-width:60px">Text</p></div>',
  'padding outside a width of its container':
      '<div style="width:600px;max-width:100%;padding:0 20px">Text</div>',
  'margins outside a table of the full width':
      '<table width="100%" style="margin-left:20px"><tr><td>a</td></tr>'
      '</table>',
  'margins that reach out of their container':
      '<div style="padding-left:40px"><div style="margin:0 calc(50% - 50vw);'
      'padding:6px;background:#eee">Text</div></div>',
  'a picture beside the label of a button':
      '<a href="https://example.com" style="display:inline-block;'
      'padding:12px 24px;background:#06c">$_picture Shop now</a>',
  'a picture in a span of a button':
      '<a href="https://example.com" style="display:inline-block;'
      'padding:12px 24px"><span>$_picture</span></a>',
  'a picture in a block of an inline box':
      '<div style="display:inline-block"><span><div>$_picture</div></span>'
      '</div>',
  'a picture in a table of an inline box':
      '<div style="display:inline-block"><table><tr><td>$_picture</td></tr>'
      '</table></div>',
  'a box as wide as its text':
      '<div style="width:max-content">$_sentence</div>',
  'a box at least as wide as its text':
      '<div style="min-width:max-content">$_sentence</div>',
  'a width of its container in a nowrap line':
      '<div style="white-space:nowrap"><span style="display:inline-block;'
      'width:500px;max-width:100%">Text</span> and some words</div>',
  'a button of its container in a nowrap line':
      '<div style="white-space:nowrap"><a href="https://example.com" '
      'style="display:inline-block;width:500px;max-width:min(100%, 300px)">'
      'Text</a> and some words</div>',
  'a table of its container in a nowrap line':
      '<div style="white-space:nowrap"><table style="display:inline-table;'
      'width:500px;max-width:100%"><tr><td>Text</td></tr></table> and some '
      'words</div>',
  'a hidden line with a width of its own':
      '<div style="max-height:0;overflow:hidden;width:600px">Preview</div>'
      '<div style="opacity:0;height:0;width:600px">Preview</div>',
};

const _sentence =
    'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod '
    'tempor incididunt';

// Every glyph of the test engine's own font is a square.
const _font = 'HtmlEmailTestSans';

void main() {
  const estimateWidth = 1400.0;

  Future<HtmlRenderReport> report(
    WidgetTester tester,
    String html,
    double width, {
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 2000);
    addTearDown(tester.view.reset);
    late HtmlRenderReport last;
    await tester.pumpWidget(const SizedBox());
    await pumpHtmlEmail(
      tester,
      html,
      width: width,
      textScale: textScale,
      config: HtmlRenderConfig(
        defaultFontFamily: _font,
        fallbackFontFamily: _font,
        onRenderReport: (report) => last = report,
      ),
    );
    await tester.pump();
    return last;
  }

  double fitsFrom(WidgetTester tester) =>
      tester.widget<FitToWidth>(find.byType(FitToWidth)).fitsFrom;

  for (final MapEntry(key: name, value: html) in _messages.entries) {
    for (final textScale in const [1.0, 1.3]) {
      testWidgets('the estimate holds $name, text x$textScale', (tester) async {
        await report(tester, html, estimateWidth, textScale: textScale);
        // The narrowest view the message is said to fit, and those around it.
        final needed = fitsFrom(tester);
        for (final width in {
          if (needed.isFinite) math.max(100.0, needed.ceilToDouble()),
          320.0,
          375.0,
        }) {
          final measured = await report(
            tester,
            html,
            width,
            textScale: textScale,
          );
          if (fitsFrom(tester) <= width) {
            expect(measured.fitScale, 1, reason: 'at $width px');
          }
        }
      });
    }
  }

  testWidgets('the estimate of a wide view holds in a narrow one', (
    tester,
  ) async {
    // The box shrinks as the view grows: 440 px in a view of 320.
    const html = '<div style="width:calc(600px - 50%)">Text</div>';
    await report(tester, html, estimateWidth);
    expect(fitsFrom(tester), greaterThanOrEqualTo(600));
  });

  testWidgets('a view that gets narrower scales what sticks out of it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const config = HtmlRenderConfig(
      defaultFontFamily: _font,
      fallbackFontFamily: _font,
    );
    for (final outside in ['padding:0 20px', 'margin:0 20px']) {
      await tester.pumpWidget(const SizedBox());
      // The narrow view keeps what the wide one has built.
      for (final width in [800.0, 320.0]) {
        tester.view.physicalSize = Size(width, 2000);
        await pumpHtmlEmail(
          tester,
          '<div style="width:600px;max-width:min(100%, 600px);$outside">'
          '$_sentence</div>',
          width: width,
          config: config,
        );
        await tester.pump();
        expect(
          tester
              .getRect(find.textContaining('Lorem', findRichText: true))
              .right,
          lessThanOrEqualTo(width),
          reason: outside,
        );
      }
    }
  });

  testWidgets('a message that fits is still split', (tester) async {
    for (final html in [
      '<p>One</p><div style="width:calc(100% - 20px)">Two</div><p>Three</p>',
      '<div style="padding:0 20px"><p>One</p>'
          '<div style="width:min(100%, 600px)">Two</div></div><p>Three</p>',
      '<p>One</p><div style="width:600px;max-width:min(100%, 600px)">Two'
          '</div><p>Three</p>',
      '<p>私たちのサービスをご利用いただきありがとうございます。</p><p>東京都千代田区</p>',
    ]) {
      final view = await report(tester, html, 375);
      expect(view.fitScale, 1, reason: html);
      final geometry = geometryOf(tester, find.byType(HtmlEmailView));
      late HtmlRenderReport sliver;
      await tester.pumpWidget(
        htmlEmailTestHost(
          CustomScrollView(
            slivers: [
              SliverHtmlEmail(
                html: html,
                config: HtmlRenderConfig(
                  defaultFontFamily: _font,
                  fallbackFontFamily: _font,
                  onRenderReport: (r) => sliver = r,
                ),
              ),
            ],
          ),
          width: 375,
          scrollable: false,
        ),
      );
      await tester.pump();
      expect(sliver.chunkCount, greaterThan(1), reason: html);
      expect(
        tester
            .renderObject<RenderSliver>(find.byType(SliverHtmlEmail))
            .geometry!
            .scrollExtent,
        closeTo(geometry.extent, 0.01),
      );
    }
  });

  testWidgets('what the author hides does not scale the message', (
    tester,
  ) async {
    for (final hidden in [
      'max-height:0;overflow:hidden',
      'opacity:0',
      'visibility:hidden',
    ]) {
      for (final html in [
        '<div style="$hidden"><table width="600"><tr><td>Preview</td></tr>'
            '</table></div><p>Text</p>',
        // A box with `visibility:hidden` keeps its place, so its own width
        // counts, as in browsers.
        if (!hidden.startsWith('visibility')) ...[
          '<div style="$hidden;width:600px">Preview</div><p>Text</p>',
          '<div style="$hidden;min-width:600px">Preview</div><p>Text</p>',
        ],
      ]) {
        final measured = await report(tester, html, 375);
        expect(measured.fitScale, 1, reason: html);
      }
    }
  });

  testWidgets('a box that shows despite a size of zero scales the message', (
    tester,
  ) async {
    for (final style in [
      'width:0;min-width:600px',
      'width:600px;height:0;min-height:60px',
    ]) {
      final measured = await report(
        tester,
        '<div style="overflow:hidden;$style">Text</div><p>Text</p>',
        375,
      );
      expect(measured.fitScale, 375 / 600, reason: style);
      expect(fitsFrom(tester), double.infinity, reason: style);
    }
    // Nor does a table give way to a height of its own.
    final measured = await report(
      tester,
      '<table width="600" style="max-height:0;overflow:hidden">'
      '<tr><td width="300">a</td><td width="300">b</td></tr></table>',
      375,
    );
    expect(measured.fitScale, 375 / 600);
    expect(fitsFrom(tester), double.infinity);
  });

  testWidgets('a fixed width gives way to a max-width of its container', (
    tester,
  ) async {
    for (final max in ['100%', 'calc(100% - 20px)', 'min(100%, 600px)']) {
      for (final html in [
        '<div style="width:600px;max-width:$max">Text</div>',
        '<div style="display:inline-block;width:600px;max-width:$max">Text'
            '</div>',
        '<table width="600" style="max-width:$max"><tr><td>Text</td></tr>'
            '</table>',
      ]) {
        final measured = await report(tester, html, 375);
        expect(measured.fitScale, 1, reason: html);
      }
    }
  });

  testWidgets('text without spaces does not scale the message', (tester) async {
    for (final text in [
      '尊敬的客户您好感谢您选择我们的服务您的订单已经发货请注意查收如有任何问题请随时联系我们的客服人员',
      'ありがとうございましたありがとうございましたありがとうございましたありがとうございました',
      '안녕하세요고객님주문하신상품이발송되었습니다안녕하세요고객님주문하신상품이발송되었습니다',
      'สวัสดีชาวโลกนี่คือข้อความที่ยาวมากและไม่มีช่องว่างสวัสดีชาวโลกนี่คือข้อความที่ยาวมาก',
      '\u{1F600}' * 60,
    ]) {
      final measured = await report(tester, '<p>$text</p>', 200);
      expect(measured.fitScale, 1, reason: text);
      expect(measured.naturalWidth, lessThan(150), reason: text);
    }
  });

  testWidgets('the padding of an inline box stays with its word', (
    tester,
  ) async {
    const word = '<b>Connect</b>';
    final plain = await report(tester, '<p>$word</p>', 30);
    for (final style in [
      'padding:0 20px',
      'padding:0 20px;background:#06c',
      'padding:0 19px;border:1px solid',
    ]) {
      final padded = await report(
        tester,
        '<p><a href="https://example.com" style="$style">$word</a></p>',
        30,
      );
      expect(
        padded.naturalWidth,
        closeTo(plain.naturalWidth! + 40, 1),
        reason: style,
      );
    }
  });

  test('breaksInWord keeps brackets, commas and joined emoji', () {
    bool breaks(String pair) =>
        breaksInWord(pair.codeUnitAt(0), pair.codeUnitAt(1));
    expect(breaks('東京'), isTrue);
    expect(breaks('a京'), isTrue);
    expect(breaks('京1'), isTrue);
    expect(breaks('ab'), isFalse);
    expect(breaks('京。'), isFalse);
    expect(breaks('「東'), isFalse);
    expect(breaks('ター'), isFalse);
    expect(breaks('京)'), isFalse);
    expect(breaks('\u{1F600}'), isFalse);
  });

  test('staysInContainer', () {
    bool stays(String length) => staysInContainer(
      CssLength.tryParse(length),
      fontSize: 16,
      rootFontSize: 16,
    );
    expect(stays('100%'), isTrue);
    expect(stays('calc(100% - 20px)'), isTrue);
    expect(stays('min(100%, 600px)'), isTrue);
    expect(stays('120%'), isFalse);
    expect(stays('600px'), isFalse);
    expect(stays('calc(100% + 20px)'), isFalse);
    expect(stays('max(50%, 300px)'), isFalse);
    expect(stays('calc(600px - 50%)'), isFalse);
  });
}
