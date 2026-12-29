// A float that reaches below its block (CSS 2.1 §9.5) belongs to the
// formatting context around it: the block's box ends at its own content, and
// the float is painted over the backgrounds of the blocks after it, under
// the positioned boxes (Appendix E). Expected colours and positions were
// measured in Chrome 159 with the same blocks, 20px lines and 400px width.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import 'support/hosts.dart';

const _red = 0xff990000;
const _white = 0xffffffff;
const _grey = 0xffeeeeee;
const _yellow = 0xffffee99;
const _blue = 0xffddffff;

const _greyBox = 'background:#eee';
const _yellowBox = 'background:#fe9';
const _blueBox = 'background:#dff';

/// A 60px wide red float, [height] px high.
String _float({int height = 70, String content = ''}) =>
    '<div style="float:left;width:60px;height:${height}px;'
    'background:#900">$content</div>';

String _page(String html) =>
    '<div style="font-size:16px;line-height:20px;color:#000080">$html</div>';

final _boundary = GlobalKey();

Future<void> _pump(
  WidgetTester tester,
  String html, {
  bool scrollView = false,
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(
    selection: HtmlSelectionConfig(enabled: false),
  ),
  HtmlEmailController? controller,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 600);
  addTearDown(tester.view.reset);
  final page = _page(html);
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _boundary,
        child: ColoredBox(
          color: const Color(_white),
          child: scrollView
              ? HtmlEmailScrollView(
                  html: page,
                  config: config,
                  controller: controller,
                )
              : SingleChildScrollView(
                  child: HtmlEmailView(
                    html: page,
                    config: config,
                    controller: controller,
                  ),
                ),
        ),
      ),
    ),
  );
  await settle(tester);
}

/// The painted colours of the view.
class _Pixels {
  _Pixels(this._bytes, this._width);

  static Future<_Pixels> of(WidgetTester tester) async {
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = boundary.toImageSync();
    final bytes = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final pixels = _Pixels(bytes!, image.width);
    image.dispose();
    return pixels;
  }

  final ByteData _bytes;
  final int _width;

  int at(double x, double y) {
    final i = (y.floor() * _width + x.floor()) * 4;
    return _bytes.getUint8(i + 3) << 24 |
        _bytes.getUint8(i) << 16 |
        _bytes.getUint8(i + 1) << 8 |
        _bytes.getUint8(i + 2);
  }

  /// Whether glyphs are painted in [rect] on [background].
  bool showsText(Rect rect, int background) {
    for (var x = rect.left + 1; x < rect.right - 1; x += 2) {
      if (at(x, rect.center.dy) != background) return true;
    }
    return false;
  }
}

void main() {
  for (final scrollView in [false, true]) {
    final view = scrollView ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    testWidgets('$view: two floated columns stay readable over the '
        'background of the next block', (tester) async {
      await _pump(
        tester,
        '<div style="$_greyBox">'
        '<div style="float:left;width:50%">To<br>Anna</div>'
        '<div style="float:left;width:50%">No<br>4711</div></div>'
        '<div style="$_yellowBox;padding:30px 0 10px">Next</div>',
        scrollView: scrollView,
      );
      final pixels = await _Pixels.of(tester);
      for (final word in ['To', 'Anna', 'No', '4711']) {
        expect(
          pixels.showsText(textRect(tester, word), _yellow),
          isTrue,
          reason: word,
        );
      }
      // The columns' block has no height, so its grey is not seen.
      expect(textRect(tester, 'To').top, lessThan(20));
      expect(pixels.at(390, 5), _yellow);
      expect(pixels.at(390, 55), _yellow);
      expect(textRect(tester, 'Next').top, greaterThan(40));
    });

    testWidgets('$view: the box of a block ends above the float that '
        'overhangs it', (tester) async {
      await _pump(
        tester,
        '<div style="$_greyBox">${_float()}one</div>'
        '<div style="$_yellowBox">two</div>'
        '<div style="$_blueBox">three</div>',
        scrollView: scrollView,
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(300, 10), _grey);
      expect(pixels.at(300, 30), _yellow);
      expect(pixels.at(300, 50), _blue);
      for (final y in [2.0, 30.0, 50.0, 68.0]) {
        expect(pixels.at(5, y), _red, reason: 'at $y');
      }
      expect(pixels.at(5, 72), _white);
      expect(textRect(tester, 'two').left, 60);
      expect(textRect(tester, 'three').left, 60);
    });
  }

  group('a float painted over the blocks after its own', () {
    testWidgets('through several nested blocks', (tester) async {
      await _pump(
        tester,
        '<div style="$_greyBox;padding:5px"><div style="padding:5px">'
        '<div style="background:#fff">${_float(height: 90)}one</div>'
        '<div style="$_blueBox">two</div></div></div>'
        '<div style="$_yellowBox">three</div>'
        '<div style="$_blueBox">four</div>',
      );
      final pixels = await _Pixels.of(tester);
      for (final y in [12.0, 35.0, 55.0, 65.0, 85.0]) {
        expect(pixels.at(15, y), _red, reason: 'at $y');
      }
      expect(pixels.at(300, 15), _white);
      expect(pixels.at(300, 35), _blue);
      expect(pixels.at(300, 53), _grey);
      expect(pixels.at(300, 65), _yellow);
      expect(pixels.at(300, 85), _blue);
    });

    testWidgets('in a table cell, which holds it', (tester) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0" width="100%"><tr>'
        '<td style="$_greyBox"><div style="background:#fff">${_float()}one'
        '</div><div style="$_blueBox">two</div></td></tr>'
        '<tr><td style="$_yellowBox">three</td></tr></table>',
      );
      final pixels = await _Pixels.of(tester);
      for (final y in [5.0, 30.0, 65.0]) {
        expect(pixels.at(5, y), _red, reason: 'at $y');
      }
      expect(pixels.at(300, 10), _white);
      expect(pixels.at(300, 30), _blue);
      expect(pixels.at(300, 55), _grey);
      expect(textRect(tester, 'three').top, greaterThanOrEqualTo(70));
    });

    testWidgets('out of a list item, with the markers over it', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="$_greyBox">${_float()}one</li>'
        '<li style="$_yellowBox">two</li></ul>'
        '<div style="$_blueBox">three</div>',
      );
      final pixels = await _Pixels.of(tester);
      for (final y in [2.0, 30.0, 45.0, 68.0]) {
        expect(pixels.at(45, y), _red, reason: 'at $y');
      }
      expect(pixels.at(300, 10), _grey);
      expect(pixels.at(300, 30), _yellow);
      expect(pixels.at(300, 50), _blue);
      // The second marker hangs before its line, over the float.
      expect(
        pixels.showsText(const Rect.fromLTRB(75, 20, 100, 40), _red),
        isTrue,
      );
    });

    testWidgets('past rounded corners, which clip nothing without overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="$_greyBox;border-radius:8px;padding:4px">'
        '${_float(content: 'x<br>y<br>z')}one</div>'
        '<div style="$_yellowBox">two</div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(300, 26), _grey);
      expect(pixels.at(300, 35), _yellow);
      expect(pixels.at(50, 35), _red);
      expect(pixels.at(50, 70), _red);
    });

    testWidgets('of a translucent block', (tester) async {
      await _pump(
        tester,
        '<div style="opacity:.5;background:#fff">${_float()}one</div>'
        '<div style="$_yellowBox">two</div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(300, 30), _yellow);
      expect(pixels.at(5, 30), isNot(_yellow));
      expect(pixels.at(5, 30), isNot(_red));
    });

    testWidgets('when a later layout stops floating its block', (tester) async {
      const html =
          '<style>.a{float:left;width:100%;clear:left}'
          '@media (max-width:480px){.a{float:none}}</style>';
      for (final width in [600.0, 400.0, 600.0]) {
        await _pump(
          tester,
          '$html<div class="a">${_float()}one</div>'
          '<div style="$_yellowBox;clear:left">two</div>',
          width: width,
        );
        final pixels = await _Pixels.of(tester);
        expect(pixels.at(5, 5), _red, reason: 'width $width');
        expect(pixels.at(5, 65), _red, reason: 'width $width');
        expect(pixels.at(300, 75), _yellow, reason: 'width $width');
      }
    });
  });

  group('positioned boxes', () {
    testWidgets('are painted over the float, the block around them under it', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="$_greyBox">${_float()}one</div>'
        '<div style="$_yellowBox"><div style="position:relative;left:-30px;'
        'background:#fff">two</div></div>'
        '<div style="$_blueBox">a <b style="position:relative;top:1px">b</b>'
        '</div>',
      );
      final pixels = await _Pixels.of(tester);
      // The moved box covers the float; the yellow and blue ones do not.
      expect(pixels.at(5, 30), _white);
      expect(pixels.at(385, 30), _yellow);
      expect(pixels.at(5, 50), _red);
      expect(pixels.at(55, 50), _red);
      expect(pixels.at(300, 50), _blue);
    });

    testWidgets('leave a rounded block around them under the float', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="$_greyBox">${_float()}one</div>'
        '<div style="$_yellowBox;border-radius:4px">'
        'a <b style="position:relative;top:1px">b</b></div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(30, 30), _red);
      expect(pixels.at(300, 30), _yellow);
    });

    testWidgets('under the blocks with a negative z-index', (tester) async {
      await _pump(
        tester,
        '<div style="$_greyBox">${_float()}one</div>'
        '<div style="position:relative;z-index:-1;$_yellowBox">two</div>'
        '<div style="position:relative;z-index:2;$_blueBox">three</div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(5, 30), _red);
      expect(pixels.at(300, 30), _yellow);
      expect(pixels.at(5, 50), _blue);
    });

    testWidgets('keep their own floats, painted over the blocks after them', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="position:relative;$_greyBox">${_float()}one</div>'
        '<div style="$_yellowBox">two</div>'
        '<div style="$_blueBox">three</div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(300, 10), _grey);
      expect(pixels.at(300, 30), _yellow);
      expect(pixels.at(5, 30), _red);
      expect(pixels.at(5, 50), _red);
    });
  });

  for (final (name, open, close) in [
    (
      'a fieldset',
      '<fieldset style="margin:0;padding:0;border:0',
      '</fieldset>',
    ),
    ('a grid item', '<div style="display:grid"><div style="', '</div></div>'),
  ]) {
    testWidgets('$name holds its floats', (tester) async {
      await _pump(
        tester,
        '$open;$_greyBox">${_float()}one$close'
        '<div style="$_yellowBox">two</div>',
      );
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(300, 65), _grey);
      expect(pixels.at(300, 75), _yellow);
      expect(pixels.at(5, 65), _red);
      expect(textRect(tester, 'two').left, 0);
    });
  }

  testWidgets('a positioned box that scrolls on its own stays beside the '
      'float', (tester) async {
    // Chrome: beside the float however high it is, or below it when it does
    // not fit.
    final text = 'word ' * 60;
    await _pump(
      tester,
      '${_float(height: 30)}<div style="position:relative;overflow:auto;'
      '$_yellowBox">$text</div>'
      '${_float(height: 30)}<div style="position:relative;width:380px;'
      'overflow:auto;$_blueBox">wide</div>',
    );
    final first = textRect(tester, 'word');
    expect(first.left, 60);
    expect(first.top, lessThan(20));
    final wide = textRect(tester, 'wide');
    expect(wide.left, 0);
    final pixels = await _Pixels.of(tester);
    expect(pixels.at(5, 5), _red);
    expect(pixels.at(5, 40), _white);
    expect(pixels.at(5, wide.top - 25), _red);
  });

  testWidgets('overflow:hidden holds the float and cuts what reaches out', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="overflow:hidden;$_greyBox">${_float()}one</div>'
      '<div style="overflow:hidden;height:20px;$_yellowBox">${_float()}two'
      '</div><div style="$_blueBox">three</div>',
    );
    final pixels = await _Pixels.of(tester);
    expect(pixels.at(300, 65), _grey);
    expect(pixels.at(5, 65), _red);
    expect(pixels.at(300, 80), _yellow);
    expect(pixels.at(5, 80), _red);
    expect(pixels.at(5, 91), _blue);
  });

  group('the part that overhangs', () {
    testWidgets('is hit before the block under it', (tester) async {
      final links = <String>[];
      await _pump(
        tester,
        '<div style="$_greyBox"><div>'
        '<a href="https://example.com/float" style="float:left;width:60px;'
        'height:70px;background:#900">F</a>one</div></div>'
        '<a href="https://example.com/next" style="display:block;$_yellowBox">'
        'two</a><div style="$_blueBox">three</div>',
        config: HtmlRenderConfig(
          selection: const HtmlSelectionConfig(enabled: false),
          links: HtmlLinkCallbacks(onTap: (link) => links.add(link.url)),
        ),
      );
      await tester.tapAt(const Offset(10, 30));
      await tester.tapAt(const Offset(10, 65));
      await tester.tapAt(const Offset(200, 30));
      await tester.pumpAndSettle();
      expect(links, [
        'https://example.com/float',
        'https://example.com/float',
        'https://example.com/next',
      ]);
    });

    testWidgets('belongs to the block link around it', (tester) async {
      final links = <String>[];
      await _pump(
        tester,
        '<a href="https://example.com/card" style="display:block;$_greyBox">'
        '<div>${_float()}one</div></a>'
        '<div style="position:relative"><div>'
        '<a href="https://example.com/own" style="float:right;width:60px;'
        'height:70px;background:#900">F</a>two</div></div>'
        '<div style="$_blueBox">three</div>',
        config: HtmlRenderConfig(
          selection: const HtmlSelectionConfig(enabled: false),
          links: HtmlLinkCallbacks(onTap: (link) => links.add(link.url)),
        ),
      );
      await tester.tapAt(const Offset(10, 60));
      await tester.tapAt(const Offset(380, 80));
      await tester.pumpAndSettle();
      expect(links, ['https://example.com/card', 'https://example.com/own']);
    });

    testWidgets('shows the selection', (tester) async {
      const color = Color(0xff00ff00);
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        '<div style="$_greyBox"><div style="float:left;width:100px">Order'
        '<br>4711</div>one</div><div style="$_yellowBox">two</div>',
        config: const HtmlRenderConfig(
          selection: HtmlSelectionConfig(selectionColor: color),
        ),
        controller: controller,
      );
      controller.selectAll();
      await tester.pump();
      expect(controller.selectedText, contains('4711'));
      final rect = textRect(tester, '4711');
      expect(rect.top, greaterThanOrEqualTo(20));
      final pixels = await _Pixels.of(tester);
      expect(pixels.showsText(rect, _yellow), isTrue);
      expect(pixels.at(rect.left + 1, rect.top + 1), isNot(_yellow));
    });

    testWidgets('shows the find highlights', (tester) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        '<div style="$_greyBox;border-radius:6px"><div style="float:left;'
        'width:100px">Order<br>4711</div>one</div>'
        '<div style="$_yellowBox">two</div>',
        controller: controller,
      );
      expect((await controller.find('4711')).matchCount, 1);
      await tester.pump();
      final rect = controller.debugHighlightRects.current.single;
      expect(rect, rectMoreOrLessEquals(textRect(tester, '4711')));
      final pixels = await _Pixels.of(tester);
      expect(pixels.at(rect.left + 1, rect.top + 1), isNot(_yellow));
    });

    for (final (name, open, close) in [
      ('list item', '<ul><li>', '</li></ul>'),
      ('heading', '<h1 style="font:inherit">', '</h1>'),
      ('quote', '<blockquote>', '</blockquote>'),
    ]) {
      testWidgets('stays in the semantics tree, inside its $name', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          '$open<div style="border-radius:6px;$_greyBox">'
          '<div style="float:left;width:100px">Order<br><br>'
          '<a href="https://example.com/">4711</a></div>one</div>'
          '$close<div style="$_yellowBox">two<br>three<br>four</div>',
        );
        Rect bounds(SemanticsNode node) {
          var rect = node.rect;
          for (SemanticsNode? n = node; n != null; n = n.parent) {
            if (n.transform case final transform?) {
              rect = MatrixUtils.transformRect(transform, rect);
            }
          }
          return rect;
        }

        final node = find.semantics.byLabel(RegExp('4711')).evaluate().last;
        final word = textRect(tester, '4711').deflate(1);
        expect(bounds(node).contains(word.center), isTrue);
        for (var n = node.parent; n != null; n = n.parent) {
          expect(bounds(n).contains(word.center), isTrue, reason: '$n');
        }
        handle.dispose();
      });
    }
  });

  testWidgets('every text is painted once, whatever holds the float and '
      'follows it', (tester) async {
    const boxes = [
      '',
      'padding:4px;border:1px solid',
      'position:relative',
      'position:relative;z-index:-1',
      'opacity:.5',
      'border-radius:4px;$_greyBox',
      'overflow:hidden',
      'overflow:clip',
      'height:10px',
      'outline:1px solid red',
      'float:right',
    ];
    final paints = <RenderObject, int>{};
    addTearDown(() => debugOnProfilePaint = null);
    for (final outer in boxes) {
      for (final next in boxes) {
        paints.clear();
        debugOnProfilePaint = (child) =>
            paints[child] = (paints[child] ?? 0) + 1;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          htmlEmailTestHost(
            HtmlEmailView(
              html:
                  '<div style="$outer"><div style="$_yellowBox">'
                  '${_float(content: 'in')}one</div></div>'
                  '<div style="$next">two <b style="position:relative;top:1px">three'
                  '</b></div><ul><li style="$next">four</li></ul>',
              config: const HtmlRenderConfig(
                selection: HtmlSelectionConfig(enabled: false),
              ),
            ),
          ),
        );
        debugOnProfilePaint = null;
        final texts = tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        );
        expect(texts.length, greaterThanOrEqualTo(4));
        for (final text in texts) {
          expect(
            paints[text],
            1,
            reason: '"${text.text.toPlainText()}" in "$outer" then "$next"',
          );
        }
      }
    }
  });

  testWidgets('a message whose floats overhang has no more layers than one '
      'whose floats do not', (tester) async {
    int layers() => tester.layers.length;
    await _pump(
      tester,
      '<div>${_float(height: 20)}one</div><div style="$_yellowBox">two</div>',
    );
    final before = layers();
    await _pump(
      tester,
      '<div>${_float()}one</div><div style="$_yellowBox">two</div>',
    );
    expect(layers(), before);
  });

  testWidgets('passes the intrinsic size checks', (tester) async {
    debugCheckIntrinsicSizes = true;
    try {
      for (final width in [400.0, 260.0]) {
        await _pump(
          tester,
          '<div style="$_greyBox">${_float()}one</div>'
          '<div style="opacity:.5">${_float()}two</div>'
          '<div style="position:relative">${_float()}three</div>'
          '<div style="overflow:clip">${_float()}four</div>'
          '<ul><li>${_float()}five</li><li>six</li></ul>'
          '<table><tr><td><div>${_float()}seven</div><div>eight</div></td>'
          '</tr></table>',
          width: width,
        );
        expect(tester.takeException(), isNull);
      }
    } finally {
      debugCheckIntrinsicSizes = false;
    }
  });

  testWidgets('a pointer over the overhang hovers its link', (tester) async {
    await _pump(
      tester,
      '<div style="$_greyBox"><a href="https://example.com/" style="float:left;'
      'width:60px;height:70px;background:#900">F</a>one</div>'
      '<div style="$_yellowBox">two</div>',
      config: HtmlRenderConfig(
        selection: const HtmlSelectionConfig(enabled: false),
        links: HtmlLinkCallbacks(onTap: (_) {}),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(10, 60));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    await mouse.moveTo(const Offset(300, 30));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      isNot(SystemMouseCursors.click),
    );
  });
}
