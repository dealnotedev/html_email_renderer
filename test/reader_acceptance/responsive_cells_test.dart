import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';
import '../support/test_fonts.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final (display, width, payWidth, editWidth, dir) in [
      ('block', 320.0, '120px', '120px', 'ltr'),
      ('inline-block', 320.0, '120px', '120px', 'ltr'),
      ('inline-block', 320.0, '50%', '120px', 'ltr'),
      ('inline-block', 320.0, '50%', '50%', 'rtl'),
      ('block', 680.0, '120px', '120px', 'ltr'),
    ]) {
      final html =
          '''
        <style>
          td { padding:12px 16px; text-align:center; background:#ddd }
          @media(max-width:480px) {
            td { display:$display; box-sizing:border-box; margin:8px }
            .pay { width:$payWidth }
            .edit { width:$editWidth }
          }
        </style>
        <table width="100%" cellspacing="0" dir="$dir"><tr>
          <td class="pay"><a href="https://example.test/pay">Pay</a></td>
          <td class="edit"><a href="https://example.test/edit">Edit</a></td>
        </tr></table>
      ''';
      for (final expand in [false, true]) {
        final policy = expand ? 'buttonCells' : 'default';
        testWidgets(
          '$reader $display $payWidth + $editWidth $dir at $width px with $policy',
          (tester) async {
            final taps = <String>[];
            final base = HtmlRenderConfig(
              defaultFontFamily: htmlTestSans,
              links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
            );
            final config = expand
                ? base.copyWith(linkHitArea: HtmlLinkHitArea.buttonCells)
                : base;
            await tester.pumpWidget(
              htmlEmailTestHost(
                scroll
                    ? HtmlEmailScrollView(html: html, config: config)
                    : HtmlEmailView(html: html, config: config),
                scrollable: !scroll,
                width: width,
              ),
            );
            await tester.pumpAndSettle();
            final pay = textRect(tester, 'Pay');
            final edit = textRect(tester, 'Edit');
            if (width == 320 && display == 'block') {
              expect(pay.bottom, lessThan(edit.top));
            } else {
              if (dir == 'rtl') {
                expect(edit.right, lessThan(pay.left));
              } else {
                expect(pay.right, lessThan(edit.left));
              }
              expect(pay.bottom, greaterThan(edit.top));
              expect(edit.bottom, greaterThan(pay.top));
            }
            if (width == 320) {
              // The gap between half-width cells and the space outside the
              // fixed-width buttons are outside the clickable border box.
              if (payWidth == '50%') {
                await tester.tapAt(Offset(160, pay.center.dy));
              } else {
                await tester.tapAt(pay.center - const Offset(64, 0));
                await tester.tapAt(Offset(310, pay.center.dy));
              }
              expect(taps, isEmpty);
            }
            await tester.tapAt(pay.center - const Offset(52, 0));
            await tester.tapAt(edit.center - const Offset(52, 0));
            expect(taps, [
              if (expand) 'https://example.test/pay',
              if (expand) 'https://example.test/edit',
            ]);
            taps.clear();
            await tester.tapAt(edit.center);
            expect(taps, ['https://example.test/edit']);
          },
        );
      }
    }
  }
}
