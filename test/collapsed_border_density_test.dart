import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  testWidgets(
    'a thin collapsed rule keeps one device pixel and zero stays zero',
    (tester) async {
      const html =
          '<!doctype html><style>'
          'table{border-collapse:collapse} td{padding:0;font:16px/20px serif}'
          '</style><table>'
          '<tr><td style="border-bottom:0.25px solid">First</td></tr>'
          '<tr><td style="border-bottom:0 solid">Second</td></tr>'
          '<tr><td>Third</td></tr></table>';
      await tester.pumpWidget(
        htmlEmailTestHost(
          const MediaQuery(
            data: MediaQueryData(devicePixelRatio: 2),
            child: HtmlEmailView(html: html),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = textRect(tester, 'First');
      final second = textRect(tester, 'Second');
      final third = textRect(tester, 'Third');
      expect(second.top - first.top, closeTo(20.5, .02));
      expect(third.top - second.top, closeTo(20, .02));
    },
  );

  for (final (scroll, overflow) in [
    (false, HtmlOverflowStrategy.clip),
    (true, HtmlOverflowStrategy.clip),
    (true, HtmlOverflowStrategy.fitToWidth),
  ]) {
    testWidgets(
      'collapsed rows follow the pixel grid (scroll: $scroll, $overflow)',
      (tester) async {
        const html =
            '<!doctype html><style>'
            'table{border-collapse:collapse} '
            'td{padding:0;font-size:16px;line-height:20px;border-bottom:1px solid black}'
            '</style><table><tr><td>First</td></tr>'
            '<tr><td>Second</td></tr><tr><td>Third</td></tr></table>';
        final config = HtmlRenderConfig(overflow: overflow);
        final reader = scroll
            ? HtmlEmailScrollView(html: html, config: config)
            : HtmlEmailView(html: html, config: config);
        for (final (density, step) in [
          (1.5, 20 + 1 / 1.5),
          (2.0, 21.0),
          (2.625, 20 + 2 / 2.625),
        ]) {
          await tester.pumpWidget(
            htmlEmailTestHost(
              MediaQuery(
                data: MediaQueryData(devicePixelRatio: density),
                child: reader,
              ),
              scrollable: !scroll,
            ),
          );
          await tester.pumpAndSettle();
          final first = textRect(tester, 'First');
          final third = textRect(tester, 'Third');
          expect(
            third.top - first.top,
            closeTo(2 * step, .02),
            reason: 'density $density',
          );
        }
      },
    );
  }
}
