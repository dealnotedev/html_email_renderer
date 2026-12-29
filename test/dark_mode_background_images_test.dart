// Background images in forced dark mode: a blocked image leaves no light
// island behind (its colours adapt like any background), a painted bitmap
// still keeps the colours around it, and gradients are adapted stop by stop
// with the text over them readable against every stop.

import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/css/email_color_transform.dart';
import 'package:html_email_renderer/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

Map<String, HtmlStyle> _forcedDark(String html, {bool imagesPaint = true}) {
  final document = HtmlEmailParser().parse(html);
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)),
    availableWidth: 600,
    brightness: Brightness.dark,
    canvasColor: _canvas,
    colorTransform: EmailColorTransform(),
    paintsBackgroundImage: (_) => imagesPaint,
  );
  final found = <String, HtmlStyle>{};
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    if (element.id.isNotEmpty) found[element.id] = style;
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.root, const HtmlStyle(fontSize: 16));
  return found;
}

List<Color> _stops(HtmlStyle style) => [
  for (final image in style.backgroundLayers!.images!)
    if (image is CssGradient) ...image.colors,
];

Color _textColor(WidgetTester tester, String text) {
  Color? found;
  void visit(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      if (span.text?.contains(text) ?? false) found = style.color;
      for (final child in span.children ?? <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RichText),
    ),
  )) {
    visit(rich.text, const TextStyle());
  }
  expect(found, isNotNull, reason: text);
  return found!;
}

const _patterned =
    '<body style="background:#fff">'
    '<table id="frame" background="https://example.com/pattern.png" '
    'bgcolor="#ffffff" width="100%"><tr><td id="cell">'
    '<div id="card" style="background:#f4f4f4"><p id="text" '
    'style="color:#333333">Card text</p></div>'
    '<p id="loose" style="color:#333333">Frame text</p>'
    '</td></tr></table></body>';

void main() {
  // `background-clip: text`: the background is what is read, so it adapts
  // like text on the canvas, not like a surface.
  group('a background painted through the text', () {
    const clip = '-webkit-background-clip:text;color:transparent';
    // The least contrast on [backdrop] of [style]'s text, between the stops
    // of a gradient too.
    double least(HtmlStyle style, Color backdrop) {
      final color = style.toTextStyle().color!;
      if (color.a > 0) return _contrast(color, backdrop);
      final stops = _stops(style);
      return [
        for (var i = 0; i + 1 < stops.length; i++)
          for (var t = 0.0; t <= 1; t += 0.05)
            _contrast(Color.lerp(stops[i], stops[i + 1], t)!, backdrop),
      ].reduce((a, b) => a < b ? a : b);
    }

    test('is as readable as ordinary text of its size', () {
      for (final colors in [
        '#f00,#00f',
        '#667eea,#764ba2',
        '#111,#444',
        '#ffd700,#ff8c00',
        '#0f0,#00f,#f0f',
        '#fff,#00f',
        'rgba(0,0,0,.4),#00f',
      ]) {
        final gradient = 'background:linear-gradient(90deg,$colors);$clip';
        final styles = _forcedDark(
          '<h1 id="large" style="font-size:32px;$gradient">Heading</h1>'
          '<p id="small" style="font-size:14px;$gradient">Paragraph</p>',
        );
        expect(least(styles['large']!, _canvas), greaterThanOrEqualTo(3));
        expect(least(styles['small']!, _canvas), greaterThanOrEqualTo(4.5));
        // Still a gradient.
        expect(_stops(styles['large']!).toSet(), hasLength(greaterThan(1)));
      }
    });

    test('a colour clipped to the text adapts like text too', () {
      final style = _forcedDark(
        '<h1 id="t" style="background:#003;$clip">Heading</h1>',
      )['t']!;
      expect(style.backgroundColor!.computeLuminance(), greaterThan(0.1));
      expect(_contrast(style.backgroundColor!, _canvas), greaterThan(3));
    });

    test('is no backdrop for the text inside', () {
      final styles = _forcedDark(
        '<h1 id="t" style="background:linear-gradient(#ff0,#ff0);$clip">Sale '
        '<span id="own" style="color:#333">today</span></h1>'
        '<h1><span id="plain" style="color:#333">today</span></h1>',
      );
      expect(styles['own']!.color, styles['plain']!.color);
    });

    test('keeps colours that already read on a dark surface', () {
      final style = _forcedDark(
        '<div style="background:#1a1a2e"><h1 id="t" style="'
        'background:linear-gradient(90deg,#ffffff,#a5b4fc);$clip">Hero</h1>'
        '</div>',
      )['t']!;
      expect(_stops(style), const [Color(0xffffffff), Color(0xffa5b4fc)]);
    });

    test('one solid colour where the contrast is not known', () {
      final many = [for (var i = 0; i < 80; i++) i.isEven ? '#a00' : '#00a'];
      for (final background in [
        'background-image:url(https://example.com/texture.png)',
        'background-image:linear-gradient(90deg,${many.join(',')})',
      ]) {
        final styles = _forcedDark(
          '<h1 id="t" style="$background;$clip">Sale '
          '<b id="inner" style="-webkit-text-fill-color:transparent">now</b> '
          '<b id="own" style="color:#0a0">here</b></h1>',
        );
        for (final id in ['t', 'inner', 'own']) {
          final color = styles[id]!.toTextStyle().color!;
          expect(color.a, 1, reason: id);
          expect(_contrast(color, _canvas), greaterThanOrEqualTo(3));
        }
        expect(styles['inner']!.toTextStyle().color, styles['t']!.color);
        expect(styles['own']!.color, isNot(styles['t']!.color));
        expect(styles['t']!.backgroundLayers?.images, isNull);
      }
    });

    test('text that could not be seen stays so', () {
      final style = _forcedDark(
        '<p id="t" style="background:linear-gradient(#fff,#fefefe);$clip">'
        'Preheader</p>',
      )['t']!;
      expect(least(style, _canvas), lessThan(1.2));
    });

    test('-webkit-text-fill-color adapts like a text colour', () {
      final styles = _forcedDark(
        '<p id="fill" style="-webkit-text-fill-color:#003366">Text</p>'
        '<p id="color" style="color:#003366">Text</p>',
      );
      expect(
        styles['fill']!.toTextStyle().color,
        styles['color']!.toTextStyle().color,
      );
    });
  });

  group('blocked background images', () {
    test('a blocked pattern frame adapts like a plain background', () {
      final styles = _forcedDark(_patterned, imagesPaint: false);
      // Chrome with the image blocked: a white frame. Adapted: the canvas.
      expect(styles['frame']!.backgroundColor, _canvas);
      // Its text is light text, readable on the frame.
      final loose = styles['loose']!.color!;
      expect(_contrast(loose, _canvas), greaterThanOrEqualTo(4.5));
      expect(loose.computeLuminance(), greaterThan(0.3));
      // The card inside keeps its step above the frame.
      final card = styles['card']!.backgroundColor!;
      expect(card.computeLuminance(), greaterThan(_canvas.computeLuminance()));
      expect(card.computeLuminance(), lessThan(0.05));
    });

    test('a painted pattern keeps the colours around it', () {
      final styles = _forcedDark(_patterned);
      // Bitmap contrast is unknown: the source colours stay.
      expect(styles['frame']!.backgroundColor, const Color(0xffffffff));
      expect(styles['loose']!.color, const Color(0xff333333));
    });

    testWidgets('the view treats the default blocked remote image as absent', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html: _patterned,
                config: const HtmlRenderConfig(
                  colorMode: HtmlEmailColorMode.dark,
                  selection: HtmlSelectionConfig(enabled: false),
                ),
              ),
            ),
          ),
        ),
      );
      // Remote images are blocked by default: the frame text is adapted.
      final color = _textColor(tester, 'Frame text');
      expect(_contrast(color, _canvas), greaterThanOrEqualTo(4.5));
      expect(color.computeLuminance(), greaterThan(0.3));
    });

    testWidgets('an allowed remote pattern keeps its source colours', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html: _patterned,
                config: const HtmlRenderConfig(
                  colorMode: HtmlEmailColorMode.dark,
                  selection: HtmlSelectionConfig(enabled: false),
                  imageResolver: DefaultHtmlImageResolver(
                    allowRemoteImages: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(_textColor(tester, 'Frame text'), const Color(0xff333333));
    });
  });

  group('gradients', () {
    test('a light gradient is adapted stop by stop', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#ffffff, #eeeeee)"><p id="t" style="color:#222222">'
        'On the gradient</p></div></body>',
      );
      final stops = _stops(styles['g']!);
      expect(stops, hasLength(2));
      // White becomes the canvas; #eeeeee a step above it.
      expect(stops.first, _canvas);
      expect(
        stops.last.computeLuminance(),
        greaterThan(stops.first.computeLuminance()),
      );
      expect(stops.last.computeLuminance(), lessThan(0.05));
      final text = styles['t']!.color!;
      for (final stop in stops) {
        expect(_contrast(text, stop), greaterThanOrEqualTo(4.5));
      }
    });

    test('text is readable against the lightest adapted stop', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(90deg, #ffffff, #999999)"><p id="t" '
        'style="color:#000000">On the gradient</p></div></body>',
      );
      final stops = _stops(styles['g']!);
      final text = styles['t']!.color!;
      for (final stop in stops) {
        expect(_contrast(text, stop), greaterThanOrEqualTo(4.5));
      }
    });

    test('a dark brand gradient with white text is kept', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#0b3d91, #0b5394);color:#ffffff">'
        '<p id="t">Header</p></div></body>',
      );
      expect(_stops(styles['g']!), const [
        Color(0xff0b3d91),
        Color(0xff0b5394),
      ]);
      expect(styles['t']!.color, const Color(0xffffffff));
    });

    test('a gradient over a blocked image is still adapted', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#ffffff, #f4f4f4), url(https://example.com/a.png)">'
        '<p id="t" style="color:#333">Text</p></div></body>',
        imagesPaint: false,
      );
      final stops = _stops(styles['g']!);
      expect(stops.every((stop) => stop.computeLuminance() < 0.05), isTrue);
      expect(
        _contrast(styles['t']!.color!, stops.last),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}
