import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

Color _color(WidgetTester tester, String text) {
  for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
    Color? color;
    widget.text.visitChildren((span) {
      if (span is TextSpan && span.text == text) color = span.style?.color;
      return color == null;
    });
    if (color != null) return color!;
  }
  throw StateError('Missing text: $text');
}

void main() {
  testWidgets(
    'high contrast raises too-light text without revealing a preheader',
    (tester) async {
      Widget host(HtmlEmailColorMode mode) => MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html:
                '<p style="color:#999">Normal</p>'
                '<p style="color:#999;font-size:26px">Large</p>'
                '<p style="color:white">Preheader</p>',
            config: HtmlRenderConfig(
              colorMode: mode,
              accessibility: const HtmlAccessibilityConfig(
                highContrast: HtmlHighContrastMode.always,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(HtmlEmailColorMode.auto));
      final normal = _color(tester, 'Normal');
      final large = _color(tester, 'Large');
      const white = Color(0xffffffff);
      expect(
        HtmlOklabColorTransform.contrast(normal, white),
        greaterThanOrEqualTo(7),
      );
      expect(
        HtmlOklabColorTransform.contrast(large, white),
        greaterThanOrEqualTo(4.5),
      );
      expect(_color(tester, 'Preheader'), white);
      await tester.pumpWidget(host(HtmlEmailColorMode.original));
      expect(_color(tester, 'Normal'), const Color(0xff999999));
    },
  );

  testWidgets('high contrast draws gradient text in one solid colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html:
                '<h1 style="background:linear-gradient(90deg,#f99,#99f);'
                '-webkit-background-clip:text;color:transparent">Heading</h1>'
                '<p style="font-size:14px;background-color:#999;'
                'background-clip:text;-webkit-text-fill-color:transparent">'
                'Paragraph</p>'
                '<p style="font-size:14px;-webkit-text-fill-color:#999">'
                'Filled</p>',
            config: HtmlRenderConfig(
              accessibility: HtmlAccessibilityConfig(
                highContrast: HtmlHighContrastMode.always,
              ),
              selection: HtmlSelectionConfig(enabled: false),
            ),
          ),
        ),
      ),
    );
    const white = Color(0xffffffff);
    for (final (text, contrast) in [
      ('Heading', 4.5),
      ('Paragraph', 7.0),
      ('Filled', 7.0),
    ]) {
      final color = _color(tester, text);
      expect(color.a, 1, reason: text);
      expect(
        HtmlOklabColorTransform.contrast(color, white),
        greaterThanOrEqualTo(contrast),
        reason: text,
      );
    }
    // Nothing is painted through the text any more.
    expect(
      tester.renderObject(find.byType(HtmlEmailView)),
      paintsExactlyCountTimes(#saveLayer, 0),
    );
  });
}
