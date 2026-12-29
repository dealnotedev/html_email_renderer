import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';
import 'support/painted_ink.dart';

const _red = Color(0xffff0000);

/// "Mk" in red, to measure its glyphs where they are painted.
const _mark = '<font color="#ff0000">Mk</font>';

const _image =
    '<img width="20" height="20" src="data:image/png;base64,iVBORw0KGgoAAAANS'
    'UhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5E'
    'rkJggg==">';

/// Twice the size up to 14px, less for larger text, as Android scales.
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 14 ? fontSize * 2 : fontSize + 14;

  @override
  double get textScaleFactor => 2;
}

const _scalers = <TextScaler>[
  TextScaler.linear(1.3),
  TextScaler.linear(1.5),
  TextScaler.linear(2),
  _NonlinearScaler(),
];

Future<void> _pump(
  WidgetTester tester,
  String html,
  TextScaler scaler, {
  double width = 700,
  HtmlEmailController? controller,
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) => tester.pumpWidget(
  htmlEmailTestHost(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: scaler),
        child: HtmlEmailView(
          html: html,
          controller: controller,
          config: config,
        ),
      ),
    ),
    width: width,
    scrollable: false,
  ),
);

/// The painted size of the red text of [html] at [scaler].
Future<Size> _inkSize(
  WidgetTester tester,
  String html,
  TextScaler scaler,
) async {
  await _pump(tester, html, scaler);
  final ink = (await paintedInk(tester, [_red])).single;
  expect(ink, isNotNull, reason: html);
  return ink!.size;
}

void main() {
  group('text in an inline box grows once with the text scale', () {
    for (final (name, html, size) in const [
      (
        'an inline-block',
        '<p>a <span style="display:inline-block">$_mark'
            '</span> b</p>',
        14.0,
      ),
      (
        'a badge',
        '<p>a <span style="display:inline-block;padding:2px 6px;'
            'background:#eee;border-radius:9px;font-size:11px">$_mark</span>'
            '</p>',
        11.0,
      ),
      (
        'a button link',
        '<p>a <a href="https://example.com" style="display:'
            'inline-block;padding:5px 10px;background:#eee">$_mark</a></p>',
        14.0,
      ),
      (
        'a full-width button',
        '<p><a href="https://example.com" style="display:'
            'inline-block;width:100%">$_mark</a></p>',
        14.0,
      ),
      (
        'a larger inline-block',
        '<p>a <span style="display:inline-block;'
            'font-size:20px">$_mark</span></p>',
        20.0,
      ),
      (
        'a superscript',
        '<p>a<sup style="font-size:10px">$_mark</sup></p>',
        10.0,
      ),
      (
        'a subscript link',
        '<p>a<a href="https://example.com"><sub '
            'style="font-size:10px">$_mark</sub></a></p>',
        10.0,
      ),
      (
        'a top-aligned span',
        '<p>a <span style="font-size:10px;vertical-align:'
            'top">$_mark</span></p>',
        10.0,
      ),
      (
        'a nowrap run',
        '<p>on <span style="white-space:nowrap">5 May $_mark'
            '</span> or later</p>',
        14.0,
      ),
      (
        'a nested inline-block',
        '<p>a <span style="display:inline-block">b '
            '<span style="display:inline-block">c <span style="display:'
            'inline-block">$_mark</span></span></span></p>',
        14.0,
      ),
      (
        'a column in a font-size:0 row',
        '<div style="font-size:0"><div style='
            '"display:inline-block;width:300px;font-size:14px">$_mark</div>'
            '</div>',
        14.0,
      ),
      (
        'a hybrid column',
        '<div><div style="display:inline-block;width:100%;'
            'max-width:300px">$_mark</div></div>',
        14.0,
      ),
      (
        'an inline table',
        '<div>a <table style="display:inline-table"><tr><td>'
            '$_mark</td></tr></table></div>',
        14.0,
      ),
      (
        'an inline flex box',
        '<div>a <span style="display:inline-flex">$_mark'
            '</span></div>',
        14.0,
      ),
    ]) {
      testWidgets(name, (tester) async {
        for (final scaler in _scalers) {
          // As large as the same text outside a box.
          final plain = await _inkSize(
            tester,
            '<p style="font-size:${size}px">$_mark</p>',
            scaler,
          );
          final boxed = await _inkSize(tester, html, scaler);
          expect(boxed.width, closeTo(plain.width, 0.7), reason: '$scaler');
          expect(boxed.height, closeTo(plain.height, 0.7), reason: '$scaler');
        }
      });
    }

    testWidgets('the bullet inside a list item too', (tester) async {
      // Chrome's bullet is square, of the font's ascent; its box is one em
      // wider.
      const html =
          '<ul style="margin:0;padding:0;list-style-position:inside">'
          '<li>$_mark</li></ul>';
      double start(double scale) => textRect(tester, 'Mk').left / scale;
      await _pump(tester, html, TextScaler.noScaling);
      final normal = start(1);
      await _pump(tester, html, const TextScaler.linear(2));
      expect(start(2), closeTo(normal, 1));
    });
  });

  group('an inline box in its scaled line', () {
    testWidgets('sits on the baseline and leaves the line height alone', (
      tester,
    ) async {
      for (final scaler in _scalers) {
        await _pump(tester, '<p>aa bb</p><p>c</p>', scaler);
        final gap = textRect(tester, 'c').top - textRect(tester, 'aa').top;
        for (final html in const [
          '<p>aa <span style="display:inline-block">bb</span></p><p>c</p>',
          '<p>aa <span style="display:inline-block">x <span style="display:'
              'inline-block">bb</span></span></p><p>c</p>',
          '<p>aa <span style="white-space:nowrap">b bb</span> d</p><p>c</p>',
        ]) {
          await _pump(tester, html, scaler);
          final text = textRect(tester, 'aa');
          final boxed = textRect(tester, 'bb');
          expect(boxed.bottom, closeTo(text.bottom, 0.5), reason: html);
          expect(boxed.height, closeTo(text.height, 0.01), reason: html);
          expect(
            textRect(tester, 'c').top - text.top,
            closeTo(gap, 1),
            reason: '$html $scaler',
          );
        }
      }
    });

    testWidgets('a superscript is raised by the shift of its line', (
      tester,
    ) async {
      // Chrome: a third of the parent's font size, plus 1px.
      for (final (scaler, fontSize) in const [
        (TextScaler.noScaling, 14.0),
        (TextScaler.linear(1.5), 21.0),
        (TextScaler.linear(2), 28.0),
      ]) {
        await _pump(
          tester,
          '<p style="line-height:3">aa<sup style="font-size:14px">bb</sup></p>',
          scaler,
        );
        final raised =
            textRect(tester, 'aa').bottom - textRect(tester, 'bb').bottom;
        expect(raised, closeTo(fontSize / 3 + 1, 0.7), reason: '$scaler');
      }
    });

    testWidgets('keeps its padding and width, as blocks do', (tester) async {
      await _pump(
        tester,
        '<div>a<span style="display:inline-block;padding:0 10px;width:200px">'
        '$_mark</span>b</div>',
        const TextScaler.linear(2),
      );
      expect(textRect(tester, 'Mk').left, closeTo(28 + 10, 0.01));
      expect(textRect(tester, 'b').left, closeTo(28 + 220, 0.01));
    });

    testWidgets('columns keep sharing the line', (tester) async {
      // Two 200px columns side by side in 450px, whatever the text scale.
      const column = 'display:inline-block;width:200px;vertical-align:top';
      for (final scaler in _scalers) {
        await _pump(
          tester,
          '<div style="font-size:0"><div style="$column;font-size:14px">'
          'left</div><div style="$column;font-size:14px">right</div></div>',
          scaler,
          width: 450,
        );
        expect(textRect(tester, 'left').left, 0);
        expect(textRect(tester, 'right').left, closeTo(200, 0.01));
        expect(textRect(tester, 'right').top, textRect(tester, 'left').top);
      }
    });

    testWidgets('follows a text scale that changes', (tester) async {
      const html = '<p>a <span style="display:inline-block">$_mark</span></p>';
      final once = await _inkSize(tester, html, const TextScaler.linear(1));
      final twice = await _inkSize(tester, html, const TextScaler.linear(2));
      expect(twice.width, closeTo(once.width * 2, 0.7));
      final again = await _inkSize(tester, html, const TextScaler.linear(1));
      expect(again, once);
    });

    testWidgets('is tapped, found and copied where it is painted', (
      tester,
    ) async {
      stubHostTextActions(tester);
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      final tapped = <String>[];
      await _pump(
        tester,
        '<p>Pay <a href="https://example.com/b" style="display:inline-block;'
        'padding:5px 10px">$_mark</a> on <span style="white-space:nowrap">'
        '5 May</span> or later</p>',
        const TextScaler.linear(2),
        controller: controller,
        config: HtmlRenderConfig(
          links: HtmlLinkCallbacks(onTap: (link) => tapped.add(link.url)),
        ),
      );
      final ink = (await paintedInk(tester, [_red])).single!;
      expect(textRect(tester, 'Mk').left, closeTo(ink.left, 0.34));
      expect(textRect(tester, 'Mk').right, closeTo(ink.right, 1));
      // The padding is the link's too; the text before it is not.
      await tester.tapAt(ink.centerRight + const Offset(8, 0));
      await tester.tapAt(ink.centerLeft - const Offset(8, 0));
      await tester.tapAt(ink.centerLeft - const Offset(12, 0));
      expect(tapped, hasLength(2));
      controller.find('Mk');
      await tester.pump();
      final found = controller.debugHighlightRects.matches.single;
      expect(found.left, closeTo(ink.left, 0.34));
      expect(found.right, closeTo(ink.right, 1));
      controller.clearFind();
      controller.selectAll();
      await tester.pump();
      expect(controller.selectedText, 'Pay Mk on 5 May or later');
    });
  });

  group('images grow with the line they are in', () {
    Future<Size> size(
      WidgetTester tester,
      String html,
      TextScaler scaler,
    ) async {
      await _pump(tester, html, scaler);
      await settle(tester);
      final image = tester.renderObject<RenderBox>(find.byType(RawImage));
      return MatrixUtils.transformRect(
        image.getTransformTo(null),
        Offset.zero & image.size,
      ).size;
    }

    testWidgets('once, in the text and in inline boxes', (tester) async {
      for (final html in const [
        '<p>a $_image</p>',
        '<p>a <span style="display:inline-block">$_image</span></p>',
        '<p>a <span style="display:inline-block">b <span style="display:'
            'inline-block">$_image</span></span></p>',
        '<p>a <a href="https://example.com" style="display:inline-block">'
            '$_image</a></p>',
        '<p>a <a href="https://example.com" style="display:inline-block">'
            '<span>$_image</span></a></p>',
      ]) {
        for (final (scaler, side) in const [
          (TextScaler.noScaling, 20.0),
          (TextScaler.linear(1.5), 30.0),
          (TextScaler.linear(2), 40.0),
        ]) {
          final drawn = await size(tester, html, scaler);
          expect(drawn.width, closeTo(side, 0.01), reason: html);
          expect(drawn.height, closeTo(side, 0.01), reason: html);
        }
      }
    });

    testWidgets('on the top or bottom of a line no taller than they are', (
      tester,
    ) async {
      for (final (align, text) in const [('top', 0.0), ('bottom', 12.0)]) {
        final image = _image.replaceFirst(
          '<img',
          '<img style="vertical-align:$align"',
        );
        for (final (open, close) in const [
          ('<p style="margin:0">', '</p><p style="margin:0">'),
          // Measured without being laid out.
          (
            '<table cellspacing="0" cellpadding="0"><tr><td>',
            '</td></tr></table>',
          ),
        ]) {
          // The image is 40px tall, the text 28px.
          expect(
            await size(
              tester,
              '${open}aa $image${close}bb',
              const TextScaler.linear(2),
            ),
            const Size(40, 40),
          );
          expect(textRect(tester, 'aa').top, closeTo(text, 0.5), reason: align);
          expect(textRect(tester, 'bb').top, closeTo(40, 0.5), reason: align);
        }
      }
    });

    testWidgets('not an image that is a block', (tester) async {
      final block = _image.replaceFirst('<img', '<img style="display:block"');
      for (final html in [
        '<div>$block</div>',
        '<div>a <div style="display:inline-block">$block</div></div>',
      ]) {
        expect(
          await size(tester, html, const TextScaler.linear(2)),
          const Size(20, 20),
          reason: html,
        );
      }
    });
  });

  testWidgets('a link drawn out of its box is tapped', (tester) async {
    final taps = <String>[];
    await pumpHtmlEmail(
      tester,
      '<p>x <span style="display:inline-block;width:30px">'
      '<a href="https://example.com/" style="padding:12px;background:#eee">'
      'Link</a></span></p>',
      textScale: 2,
      config: HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      ),
    );
    final text = textRect(tester, 'Link');
    for (var dx = -8.0; dx < text.width; dx += 8) {
      await tester.tapAt(text.topLeft + Offset(dx, 6));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, ['https://example.com/'], reason: '$dx');
      taps.clear();
    }
  });

  testWidgets('a box of a fixed size takes another text size', (tester) async {
    // The box is a relayout boundary: its text would be laid out only after
    // the line asked for its baseline.
    for (final style in [
      'width:200px;height:40px',
      'width:200px;height:40px;line-height:40px;background:#eee',
      'width:200px;max-height:0',
    ]) {
      final html =
          'Text <div style="display:inline-block;$style"><p>one</p>'
          '<p>two</p></div> more';
      Future<List<Rect>> at(double textScale) async {
        await pumpHtmlEmail(tester, html, textScale: textScale);
        expect(tester.takeException(), isNull, reason: style);
        return [
          for (final word in ['Text', 'one', 'two', 'more'])
            textRect(tester, word),
        ];
      }

      final small = await at(1);
      final large = await at(1.3);
      expect(await at(1), small, reason: style);
      await tester.pumpWidget(const SizedBox());
      expect(await at(1.3), large, reason: style);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
