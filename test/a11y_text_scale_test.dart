import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/widget/fit_to_width.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hosts.dart';

class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 14 ? fontSize * 2 : fontSize + 14;

  @override
  double get textScaleFactor => 2;
}

void main() {
  for (final scale in [1.3, 2.0]) {
    testWidgets('subscripts and superscripts stay smaller at $scale', (
      tester,
    ) async {
      await pumpHtmlEmail(
        tester,
        '<div style="font-size:16px">H<sub>2</sub>O X<sup>3</sup></div>',
        textScale: scale,
      );
      final h = textRect(tester, 'H');
      final sub = textRect(tester, '2');
      final sup = textRect(tester, '3');
      expect(h.width, closeTo(16 * scale, .5));
      // The default 'smaller' size is one 1.2 step below the parent.
      expect(sub.width, closeTo(16 / 1.2 * scale, .5));
      expect(sup.width, closeTo(16 / 1.2 * scale, .5));
      expect(sub.bottom, greaterThan(h.bottom));
      expect(sup.top, lessThan(h.top));
    });
  }

  testWidgets('inline labels follow their own nonlinear text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      htmlEmailTestHost(
        const MediaQuery(
          data: MediaQueryData(textScaler: _NonlinearScaler()),
          child: HtmlEmailView(
            html:
                '<div style="font-size:20px">A'
                '<span style="display:inline-block;font-size:12px">B</span>'
                '<strong style="font-size:22px">C</strong></div>',
          ),
        ),
      ),
    );
    expect(textRect(tester, 'A').width, closeTo(34, .5));
    expect(textRect(tester, 'B').width, closeTo(24, .5));
    expect(textRect(tester, 'C').width, closeTo(36, .5));
  });

  testWidgets('CSS indents keep their pixel width with enlarged text', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<div style="text-indent:20px">First</div>'
      '<div style="text-indent:20px">Next<span style="display:inline-block">X</span></div>',
      textScale: 2,
    );
    expect(textRect(tester, 'First').left, closeTo(20, .5));
    expect(textRect(tester, 'Next').left, closeTo(20, .5));
  });

  testWidgets('mixed content uses the same tab stops as enlarged text', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<pre style="font-size:12px;tab-size:80px">AA\tB'
      '<span style="display:inline-block">X</span></pre>',
      textScale: 2,
    );
    expect(textRect(tester, 'B').left, closeTo(80, .5));
  });

  testWidgets('fitting respects the text-scaling floor of a responsive message', (
    tester,
  ) async {
    Widget host({required bool preserveScale}) => MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(textScaler: _NonlinearScaler()),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: HtmlEmailView(
                html:
                    '<p style="white-space:nowrap">Long customer account information received</p>',
                config: HtmlRenderConfig(
                  overflow: HtmlOverflowStrategy.fitToWidth,
                  accessibility: HtmlAccessibilityConfig(
                    textScaleLimitsFitToWidth: preserveScale,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(preserveScale: true));
    double scale() =>
        tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)).scale;
    expect(scale(), 1);
    await tester.pumpWidget(host(preserveScale: false));
    expect(scale(), lessThan(1));
  });
}
