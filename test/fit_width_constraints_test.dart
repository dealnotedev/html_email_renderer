import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

Future<HtmlRenderReport> _fit(
  WidgetTester tester,
  String html, {
  HtmlOverflowStrategy overflow = HtmlOverflowStrategy.fitToWidth,
}) async {
  final reports = <HtmlRenderReport>[];
  await pumpHtmlEmail(
    tester,
    html,
    width: 360,
    config: HtmlRenderConfig(overflow: overflow, onRenderReport: reports.add),
  );
  return reports.single;
}

void main() {
  testWidgets('a wide text table with flexible columns keeps readable text', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<table width="800"><tr><td>Wide table</td><td>Fit this</td></tr></table>',
    );
    expect(report.fitScale, 1);
    final first = textRect(tester, 'Wide table');
    final second = textRect(tester, 'Fit this');
    expect(first.right, lessThan(second.left));
    expect(second.right, lessThanOrEqualTo(360));
    expect(first.height, greaterThan(12));
  });

  testWidgets('fixed columns still establish the designed width', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<table width="600" cellspacing="0" cellpadding="0">'
      '<tr><td width="180">Left</td><td>Right</td></tr></table>',
    );
    expect(report.fitScale, closeTo(.6, .001));
  });

  for (final role in ['presentation', 'none']) {
    testWidgets('single-column $role mail reflows at the reader width', (
      tester,
    ) async {
      final report = await _fit(
        tester,
        '<table role="$role" width="640" cellpadding="0" cellspacing="0">'
        '<tr><td width="640">Travel</td></tr>'
        '<tr><td align="right">07:10</td></tr></table>',
      );
      expect(report.fitScale, 1);
      expect(textRect(tester, '07:10').right, closeTo(360, .5));
    });
  }

  for (final (dir, margin, x) in [
    ('ltr', '0', 0.0),
    ('rtl', '0', 80.0),
    ('ltr', '0 auto', 40.0),
    ('ltr', '0 0 0 auto', 80.0),
    ('rtl', '0 auto 0 0', 0.0),
  ]) {
    testWidgets('capped body follows $dir with margin $margin', (tester) async {
      final html =
          '<!doctype html><html dir="$dir"><body '
          'style="max-width:600px;margin:$margin">'
          '<div dir="ltr">Marker</div><div>Tail</div></body></html>';
      for (final scroll in [false, true]) {
        await tester.pumpWidget(
          htmlEmailTestHost(
            scroll
                ? HtmlEmailScrollView(html: html)
                : HtmlEmailView(html: html),
            width: 680,
            scrollable: !scroll,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          textRect(tester, 'Marker').left,
          closeTo(x, 0.1),
          reason: 'scroll: $scroll',
        );
      }
      final insets = estimateHtmlDocumentInsets(
        HtmlEmailParser().parse(html),
        availableWidth: 680,
        config: const HtmlRenderConfig(),
      );
      expect(insets.left, x);
      expect(insets.right, 80 - x);
    });
  }

  testWidgets('text alignment positions text within a capped block', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<div style="max-width:200px;text-align:center">ABC</div>',
      width: 360,
    );
    expect(textRect(tester, 'ABC').center.dx, closeTo(100, 0.1));
  });

  testWidgets('a capped block needs auto margins to center in its parent', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<main style="padding:8px">'
      '<div style="max-width:240px">Start</div>'
      '<div style="max-width:240px;margin:0 auto">Center</div>'
      '</main>',
      width: 680,
    );
    expect(textRect(tester, 'Start').left, closeTo(8, 0.1));
    expect(textRect(tester, 'Center').left, closeTo(220, 0.1));
  });

  testWidgets('a capped block fits without shrinking the message', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<div style="width:600px;max-width:300px">XYZ</div>',
    );
    expect(report.fitScale, 1);
    expect(report.naturalWidth, 300);
  });

  testWidgets('a percentage cap uses the containing block at layout', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<div style="padding:0 20px"><div style="width:600px;'
      'max-width:100%;text-align:right">XYZ</div></div>',
    );
    expect(report.fitScale, 1);
    expect(textRect(tester, 'XYZ').right, closeTo(340, 0.1));
  });

  testWidgets('a fixed width with max-width:100% fits the viewport', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<div style="width:600px;max-width:100%;text-align:right">XYZ</div>',
    );
    expect(report.fitScale, 1);
    expect(textRect(tester, 'XYZ').right, closeTo(360, 0.1));
  });

  for (final (sizing, width) in [('content-box', 380), ('border-box', 336)]) {
    testWidgets('$sizing includes only insets outside the cap', (tester) async {
      final report = await _fit(
        tester,
        '<div style="width:600px;max-width:320px;box-sizing:$sizing;'
        'padding:0 20px;border:2px solid red;margin:0 8px">XYZ</div>',
      );
      expect(report.naturalWidth, width);
      expect(report.fitScale, closeTo(width > 360 ? 360 / width : 1, 0.001));
    });
  }

  testWidgets('min-width wins even with a responsive maximum', (tester) async {
    final report = await _fit(
      tester,
      '<div style="width:600px;max-width:100%;min-width:450px">XYZ</div>',
    );
    expect(report.naturalWidth, 450);
    expect(report.fitScale, closeTo(0.8, 0.001));
  });

  for (final width in [320.0, 540.0]) {
    testWidgets('columns with a minimum wrap inside the padded row at $width', (
      tester,
    ) async {
      String action(String label) =>
          '<div style="display:inline-block;min-width:225px;max-width:49%">'
          '<table width="225" cellpadding="0" cellspacing="0">'
          '<tr><td align="center" style="font-size:16px">'
          '<a style="display:block" href="https://example.test/$label">$label</a></td></tr>'
          '</table></div>';
      final taps = <String>[];
      HtmlRenderReport? report;
      await pumpHtmlEmail(
        tester,
        '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
        '<td align="center" style="font-size:0;padding:0 20px">'
        '${action("Confirm")}${action("Decline")}</td></tr></table>',
        width: width,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          onRenderReport: (value) => report = value,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      expect(report?.fitScale, 1);
      expect(report?.fitOverflow.horizontal, lessThan(.5));
      final confirm = textRect(tester, 'Confirm');
      final decline = textRect(tester, 'Decline');
      if (width == 320) {
        expect(decline.top, greaterThanOrEqualTo(confirm.bottom));
        expect(confirm.center.dx, closeTo(width / 2, .5));
        expect(decline.center.dx, closeTo(width / 2, .5));
      } else {
        expect(decline.top, closeTo(confirm.top, .5));
        expect(confirm.right, lessThan(decline.left));
      }
      await tester.tapAt(confirm.center);
      await tester.tapAt(decline.center);
      expect(taps, [
        'https://example.test/Confirm',
        'https://example.test/Decline',
      ]);
    });
  }

  for (final (cap, width) in [('300px', 300), ('100%', 360), ('50%', 180)]) {
    testWidgets('an HTML table capped at $cap fits at scale 1', (tester) async {
      final report = await _fit(
        tester,
        '<table width="600" style="max-width:$cap" cellpadding="0" cellspacing="0">'
        '<tr><td style="text-align:right">XYZ</td></tr></table>',
      );
      expect(report.fitScale, 1);
      expect(textRect(tester, 'XYZ').right, closeTo(width, 0.1));
    });
  }

  testWidgets('fixed-layout tables resolve a cap inside the parent padding', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<div style="padding:0 20px">'
      '<table width="600" style="table-layout:fixed;max-width:50%" '
      'cellpadding="0" cellspacing="0">'
      '<tr><td style="text-align:right">XYZ</td></tr></table></div>',
    );
    expect(report.fitScale, 1);
    expect(textRect(tester, 'XYZ').right, closeTo(20 + 320 / 2, 0.1));
  });

  testWidgets('a percentage maximum allows horizontal scroll content to fit', (
    tester,
  ) async {
    final report = await _fit(
      tester,
      '<div style="width:600px;max-width:100%;text-align:right">ABC</div>'
      '<table width="600" style="max-width:100%" cellpadding="0" cellspacing="0">'
      '<tr><td style="text-align:right">XYZ</td></tr></table>',
      overflow: HtmlOverflowStrategy.horizontalScroll,
    );
    expect(report.fitScale, 1);
    expect(report.naturalWidth, 360);
    expect(textRect(tester, 'ABC').right, closeTo(360, 0.1));
    expect(textRect(tester, 'XYZ').right, closeTo(360, 0.1));
  });
}
