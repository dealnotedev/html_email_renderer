import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart' show RawImage;

import '../support/hosts.dart';
import '../support/test_images.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<List<String>> showMessage(
      WidgetTester tester,
      String html, {
      double width = 320,
      double scale = 1,
    }) async {
      final taps = <String>[];
      final config = HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(html: html, config: config)
              : HtmlEmailView(html: html, config: config),
          width: width,
          textScale: scale,
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
      return taps;
    }

    testWidgets('$reader grows a mobile cell before the next action', (
      tester,
    ) async {
      const first = 'https://example.test/rewards';
      const second = 'https://example.test/shop';
      final taps = await showMessage(
        tester,
        '<style>@media (max-width:480px){td{display:block;width:320px;'
        'text-align:center;font-size:14px;line-height:25px}}</style>'
        '<table cellspacing="0" cellpadding="0" width="320"><tr>'
        '<td style="height:25px">Your points <a href="$first">Rewards</a></td>'
        '<td><a href="$second">Shop</a></td>'
        '</tr></table>',
        scale: 2,
      );
      final rewards = textRect(tester, 'Rewards');
      final shop = textRect(tester, 'Shop');
      expect(rewards.bottom, lessThanOrEqualTo(shop.top));
      await tester.tapAt(rewards.center);
      await tester.pump();
      await tester.tapAt(shop.center);
      await tester.pump();
      expect(taps, [first, second]);
    });

    testWidgets('$reader enlarges inline button text only once', (
      tester,
    ) async {
      final taps = await showMessage(
        tester,
        '<div style="font-size:16px">A '
        '<a href="https://example.test/go" style="display:inline-block;'
        'padding:4px;background:#eef">B</a> '
        '<span style="font-size:20px">C</span></div>',
        scale: 2,
      );
      final label = textRect(tester, 'B');
      expect(textRect(tester, 'A').width, closeTo(32, .5));
      expect(label.width, closeTo(32, .5));
      expect(textRect(tester, 'C').width, closeTo(40, .5));
      await tester.tapAt(label.center);
      await tester.pump();
      expect(taps, ['https://example.test/go']);
    });

    testWidgets(
      '$reader keeps an inline logo at its CSS size beside large text',
      (tester) async {
        final taps = await showMessage(
          tester,
          '<div style="font-size:16px">A'
          '<a href="https://example.test/logo"><img src="$kEncoded4By2Png" '
          'width="60" height="30" alt="Logo"></a>B</div>',
          scale: 2,
        );
        await settle(tester);
        final logo = tester.getRect(find.byType(RawImage));
        expect(logo.width, closeTo(60, .5));
        expect(logo.height, closeTo(30, .5));
        expect(logo.left, greaterThanOrEqualTo(textRect(tester, 'A').right));
        expect(logo.right, lessThanOrEqualTo(textRect(tester, 'B').left));
        await tester.tapAt(logo.center);
        await tester.pump();
        expect(taps, ['https://example.test/logo']);
      },
    );

    testWidgets('$reader keeps a wrapped action clear of the next button', (
      tester,
    ) async {
      const confirm = 'https://example.test/confirm';
      const cancel = 'https://example.test/cancel';
      final taps = await showMessage(
        tester,
        '<div style="font-size:14px;line-height:20px">'
        '<a href="$confirm" style="display:block;width:220px;height:40px;'
        'background:#147;color:white">Confirm order</a>'
        '<a href="$cancel" style="display:block;background:#eee">Cancel</a></div>',
        scale: 2,
      );
      final first = textRect(tester, 'Confirm');
      final second = textRect(tester, 'order');
      final next = textRect(tester, 'Cancel');
      expect(second.top, greaterThanOrEqualTo(first.bottom));
      expect(next.top, greaterThanOrEqualTo(second.bottom));
      for (final rect in [first, second, next]) {
        await tester.tapAt(rect.center);
        await tester.pumpAndSettle();
      }
      expect(taps, [confirm, confirm, cancel]);
    });

    testWidgets('$reader shares a row between two half-width voting buttons', (
      tester,
    ) async {
      const yes = 'https://example.test/yes';
      const no = 'https://example.test/no';
      final taps = await showMessage(
        tester,
        '<style>.vote{display:inline-block;width:50%;text-align:center;'
        'background:#147;color:white;padding:8px 0}</style>'
        '<a class="vote" href="$yes">Yes</a><a class="vote" href="$no">No</a>'
        '<div>Results</div>',
      );
      final first = textRect(tester, 'Yes');
      final second = textRect(tester, 'No');
      expect(second.top, lessThan(first.bottom));
      expect(second.left, greaterThan(first.right));
      expect(textRect(tester, 'Results').top, greaterThan(second.bottom));
      for (final x in [8.0, 152.0, 168.0, 312.0]) {
        await tester.tapAt(Offset(x, first.center.dy));
        await tester.pumpAndSettle();
      }
      expect(taps, [yes, yes, no, no]);
    });

    testWidgets('$reader keeps payment visible beside a 100% invoice column', (
      tester,
    ) async {
      const pay = 'https://example.test/pay';
      final taps = await showMessage(
        tester,
        '<table style="table-layout:fixed;width:100%;font-size:14px" '
        'cellpadding="0" cellspacing="0"><tr><td width="100%">Order</td>'
        '<td><a href="$pay">Pay</a></td></tr></table><div>Footer</div>',
        scale: 2,
      );
      final order = textRect(tester, 'Order');
      final button = textRect(tester, 'Pay');
      expect(button.left, greaterThanOrEqualTo(order.right));
      expect(button.right, lessThanOrEqualTo(320.1));
      expect(button.top, lessThan(order.bottom));
      expect(button.bottom, lessThanOrEqualTo(textRect(tester, 'Footer').top));
      await tester.tapAt(button.center);
      await tester.pumpAndSettle();
      expect(taps, [pay]);
    });

    for (final width in [320.0, 390.0, 680.0]) {
      testWidgets('$reader keeps the tracking ID clear of Pay at $width px', (
        tester,
      ) async {
        const pay = 'https://example.test/pay';
        final taps = await showMessage(
          tester,
          '<table style="table-layout:fixed;width:100%;font-size:14px" '
          'cellpadding="0" cellspacing="0"><tr>'
          '<td style="width:40%;white-space:nowrap">AB12345678</td>'
          '<td><a href="$pay">Pay</a></td></tr></table><div>Footer</div>',
          scale: 2,
          width: width,
        );
        final code = visibleWordRects(tester, 'AB12345678');
        final button = visibleWordRects(tester, 'Pay');
        final footer = textRect(tester, 'Footer');
        if (width == 320) {
          expect(code.length, greaterThan(1));
        } else {
          expect(code, hasLength(1), reason: 'The whole ID fits on one line');
        }
        expect(
          button,
          hasLength(1),
          reason: 'Keep the short action on one line',
        );
        for (final part in code) {
          expect(part.right, lessThanOrEqualTo(button.first.left + .1));
          expect(part.bottom, lessThanOrEqualTo(footer.top + .1));
        }
        expect(button.single.right, lessThanOrEqualTo(width + .1));
        await checkLinkFragments(tester, button, taps, pay);
      });
    }

    for (final (share, imageStyle) in [
      (98, ''),
      (100, ''),
      (100, 'max-width:100%;height:auto'),
    ]) {
      testWidgets(
        '$reader keeps a pass image beside a $share% column tappable ($imageStyle)',
        (tester) async {
          const url = 'https://example.test/pass';
          final taps = await showMessage(
            tester,
            '<table style="table-layout:fixed;width:100%" cellpadding="0" '
            'cellspacing="0"><tr><td width="$share%">Ticket</td>'
            '<td><a href="$url"><img src="$kEncoded4By2Png" alt="Open pass" '
            'style="display:block;$imageStyle" width="96" height="48"></a></td></tr></table>',
          );
          await settle(tester);
          final image = find.byType(RawImage);
          expect(tester.widget<RawImage>(image).image, isNotNull);
          final pass = tester.getRect(image);
          expect(pass.width, greaterThanOrEqualTo(80));
          expect(pass.height, greaterThanOrEqualTo(40));
          expect(
            pass.left,
            greaterThanOrEqualTo(textRect(tester, 'Ticket').right),
          );
          expect(pass.right, lessThanOrEqualTo(320.1));
          await tester.tapAt(pass.center);
          await tester.pumpAndSettle();
          expect(taps, [url]);
        },
      );
    }

    for (final cap in ['50%', '160px']) {
      testWidgets('$reader orders capped voting buttons in RTL ($cap)', (
        tester,
      ) async {
        const yes = 'https://example.test/yes';
        const no = 'https://example.test/no';
        final taps = await showMessage(
          tester,
          '<style>.vote{display:inline-block;width:100%;max-width:$cap;'
          'text-align:center;padding:8px 0}</style><div dir="rtl">\n  '
          '<a class="vote" href="$yes">כן</a>\n  <a class="vote" href="$no">לא</a>\n'
          '</div>',
          scale: 2,
        );
        final right = textRect(tester, 'כן');
        final left = textRect(tester, 'לא');
        expect(left.top, lessThan(right.bottom));
        expect(right.top, lessThan(left.bottom));
        expect(left.right, lessThan(right.left));
        await checkLinkFragments(tester, [left], taps, no);
        await checkLinkFragments(tester, [right], taps, yes);
      });
    }
  }
}
