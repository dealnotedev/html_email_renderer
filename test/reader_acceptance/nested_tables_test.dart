import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart' show RawImage;

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_fonts.dart';
import '../support/test_images.dart';
import 'preview.dart';

const _fixed =
    'style="width:100%;table-layout:fixed" '
    'cellpadding="0" cellspacing="0"';

void main() {
  final ticketHtml = readFixture('reader_acceptance/concert_ticket.html');
  const preview = bool.fromEnvironment('HTML_EMAIL_RENDERER_TICKET_PREVIEWS');
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<List<String>> render(
      WidgetTester tester,
      String html, {
      double width = 320,
      double scale = 1,
      HtmlEmailController? controller,
      String? font,
      HtmlLinkHitArea hitArea = HtmlLinkHitArea.borderBox,
    }) async {
      final taps = <String>[];
      final config = HtmlRenderConfig(
        defaultFontFamily: font,
        linkHitArea: hitArea,
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(
                  html: html,
                  config: config,
                  controller: controller,
                )
              : HtmlEmailView(
                  html: html,
                  config: config,
                  controller: controller,
                ),
          width: width,
          textScale: scale,
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
      return taps;
    }

    testWidgets('$reader leaves room for a payment table beside a wide label', (
      tester,
    ) async {
      const pay = 'https://pay.example.test/checkout';
      final taps = await render(
        tester,
        '<table $_fixed><tr><td width="100%">Order</td><td>'
        '<table $_fixed><tr><td><a href="$pay">Pay</a></td></tr></table>'
        '</td></tr></table><div>Footer</div>',
        scale: 2,
      );
      final order = textRect(tester, 'Order');
      final action = visibleWordRects(tester, 'Pay');
      expect(action, hasLength(1));
      expect(action.single.left, greaterThanOrEqualTo(order.right));
      expect(action.single.right, lessThanOrEqualTo(320.1));
      expect(action.single.top, lessThan(order.bottom));
      expect(
        action.single.bottom,
        lessThanOrEqualTo(textRect(tester, 'Footer').top),
      );
      await checkLinkFragments(tester, action, taps, pay);
    });

    testWidgets('$reader wraps a linked ID clear of the next row and payment', (
      tester,
    ) async {
      const details = 'https://pay.example.test/order';
      const pay = 'https://pay.example.test/checkout';
      const code = 'AB12345678';
      final taps = await render(
        tester,
        '<table cellpadding="0" style="width:100%;table-layout:fixed;'
        'border-collapse:collapse;font-size:14px"><tr>'
        '<td colspan="2" style="vertical-align:top">'
        '<a href="$details" style="display:block;white-space:nowrap">$code</a>'
        '</td><td rowspan="2" style="vertical-align:top">'
        '<a href="$pay">Pay</a></td></tr><tr><td>Qty</td><td>1</td></tr></table>',
        scale: 2,
      );
      final id = visibleWordRects(tester, code);
      final button = visibleWordRects(tester, 'Pay');
      final next = textRect(tester, 'Qty');
      expect(button, hasLength(1));
      for (final part in id) {
        expect(part.right, lessThanOrEqualTo(button.single.left + .1));
        expect(part.bottom, lessThanOrEqualTo(next.top + .1));
      }
      expect(id, hasLength(2));
      await checkLinkFragments(tester, id, taps, details);
      await checkLinkFragments(tester, button, taps, pay);
    });

    testWidgets('$reader keeps the normal text size beside a long reference', (
      tester,
    ) async {
      const reference = 'AB123456789012345678901234567890';
      const pay = 'https://pay.example.test/checkout';
      const greeting = '<div>Welcome</div>';
      await render(tester, greeting);
      final size = textRect(tester, 'Welcome').width;
      final taps = await render(
        tester,
        '$greeting<table $_fixed><tr>'
        '<td width="100%" nowrap>$reference</td><td>'
        '<table $_fixed><tr><td><a href="$pay">Pay</a></td></tr></table>'
        '</td></tr></table>',
      );
      expect(textRect(tester, 'Welcome').width, closeTo(size, .1));
      final button = visibleWordRects(tester, 'Pay');
      expect(button, hasLength(1));
      final parts = visibleWordRects(tester, reference);
      expect(parts.length, greaterThan(1));
      for (final part in parts) {
        expect(part.right, lessThanOrEqualTo(button.single.left + .1));
      }
      await checkLinkFragments(tester, button, taps, pay);
    });

    for (final width in [320.0, 390.0, 680.0]) {
      testWidgets('$reader keeps Pay whole in an auto table at $width px', (
        tester,
      ) async {
        const pay = 'https://pay.example.test/checkout';
        const id = 'AB12345678';
        final taps = await render(
          tester,
          '<table style="width:100%;font-size:14px" cellpadding="0" cellspacing="0">'
          '<tr><td nowrap>$id</td><td>'
          '<table $_fixed><tr><td><a href="$pay">Pay</a></td></tr></table>'
          '</td></tr></table>',
          width: width,
          scale: 2,
        );
        final parts = visibleWordRects(tester, id);
        final button = visibleWordRects(tester, 'Pay');
        expect(button, hasLength(1));
        expect(button.single.right, lessThanOrEqualTo(width + .1));
        expect(parts, hasLength(width == 320 ? 2 : 1));
        for (final part in parts) {
          expect(part.right, lessThanOrEqualTo(button.single.left + .1));
        }
        await checkLinkFragments(tester, button, taps, pay);
      });
    }

    testWidgets(
      '$reader reserves space for a responsive ticket in a subtable',
      (tester) async {
        const ticket = 'https://pay.example.test/pass';
        final taps = await render(
          tester,
          '<table $_fixed><tr><td width="100%">Boarding</td><td>'
          '<table $_fixed><tr><td><a href="$ticket">'
          '<img src="$kEncoded4By2Png" alt="Open pass" width="96" height="48" '
          'style="display:block;width:100%;max-width:96px;height:auto">'
          '</a></td></tr></table></td></tr></table>',
        );
        await settle(tester);
        final image = find.byType(RawImage);
        expect(tester.widget<RawImage>(image).image, isNotNull);
        final pass = tester.getRect(image);
        expect(pass.width, greaterThanOrEqualTo(80));
        expect(pass.height, greaterThanOrEqualTo(40));
        expect(
          pass.left,
          greaterThanOrEqualTo(textRect(tester, 'Boarding').right),
        );
        expect(pass.right, lessThanOrEqualTo(320.1));
        await checkLinkFragments(tester, [pass], taps, ticket);
      },
    );

    testWidgets('$reader fits a fluid banner without scaling the text', (
      tester,
    ) async {
      const ticket = 'https://pay.example.test/pass';
      const greeting = '<div>Welcome</div>';
      await render(tester, greeting);
      final size = textRect(tester, 'Welcome').width;
      final taps = await render(
        tester,
        '$greeting<table width="100%" cellspacing="0" cellpadding="0"><tr><td>'
        '<table $_fixed><tr><td><a href="$ticket">'
        '<img src="$kEncoded4By2Png" alt="Open pass" width="600" height="300" '
        'style="display:block;width:100%;height:auto">'
        '</a></td></tr></table></td></tr></table>',
      );
      await settle(tester);
      expect(textRect(tester, 'Welcome').width, closeTo(size, .1));
      final pass = tester.getRect(find.byType(RawImage));
      expect(pass.width, closeTo(320, .1));
      expect(pass.height, closeTo(160, .1));
      await checkLinkFragments(tester, [pass], taps, ticket);
    });

    for (final (width, scale) in [(320, 1), (320, 2), (390, 2), (680, 1)]) {
      testWidgets(
        '$reader concert ticket at $width px with ${scale * 100}% text',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width.toDouble(), 480));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          final taps = await render(
            tester,
            ticketHtml,
            width: width.toDouble(),
            scale: scale.toDouble(),
            font: htmlTestSans,
            hitArea: HtmlLinkHitArea.buttonCells,
            controller: controller,
          );
          if (preview && !scroll) {
            await writeReaderPreview(
              tester,
              controller,
              'ticket-$width-${scale}x',
            );
          }

          Future<void> reveal(String label) async {
            final result = await controller.find(label, caseSensitive: true);
            await tester.pumpAndSettle();
            expect(result.matchCount, 1, reason: label);
          }

          const number = 'СЦ-6421-9854';
          const host = 'https://show.example.test';
          await reveal(number);
          expect(controller.layoutPlainText, contains(number));
          final id = [
            ...visibleWordRects(tester, 'СЦ-6421-'),
            ...visibleWordRects(tester, '9854'),
          ];
          final open = visibleWordRects(tester, 'Открыть');
          final hall = textRect(tester, 'Зал 2');
          final time = visibleWordRects(tester, '19:00');
          expect(time, hasLength(1));
          expect(open, hasLength(1));
          for (final part in id) {
            expect(part.right, lessThan(open.single.left));
            expect(part.bottom, lessThan(hall.top));
          }
          expect(hall.right, lessThan(time.single.left));
          expect(time.single.right, lessThan(open.single.left));
          expect(time.single.top, lessThan(hall.bottom));
          expect(hall.top, lessThan(time.single.bottom));
          await checkLinkFragments(tester, id, taps, '$host/order');
          await checkLinkFragments(tester, open, taps, '$host/ticket');
          await tester.tapAt(
            Offset(open.single.left - 6, open.single.center.dy),
          );
          await tester.pumpAndSettle();
          expect(taps.last, '$host/ticket');
          expect(taps, hasLength(id.length + 2));

          await reveal('Маршрут');
          final route = visibleWordRects(tester, 'Маршрут');
          final calendar = textRect(tester, 'В календарь');
          if (width <= 480) {
            expect(route.last.bottom, lessThan(calendar.top));
          } else {
            expect(route.first.right, lessThan(calendar.left));
            expect(route.first.bottom, greaterThan(calendar.top));
            expect(route.first.top, lessThan(calendar.bottom));
          }
          await checkLinkFragments(tester, route, taps, '$host/map');
          await reveal('В календарь');
          await checkLinkFragments(
            tester,
            visibleWordRects(tester, 'В календарь'),
            taps,
            '$host/calendar',
          );
        },
      );
    }

    testWidgets(
      '$reader keeps a fluid image link with no pixel size in a colspan',
      (tester) async {
        const ticket = 'https://pay.example.test/pass';
        const code = 'AB123456789012345678901234567890';
        final taps = await render(
          tester,
          '<table $_fixed><tr><td nowrap>$code</td><td colspan="2">'
          '<a href="$ticket"><img src="$kEncoded4By2Png" alt="Open pass" '
          'style="display:block;width:100%;height:auto"></a></td></tr></table>',
        );
        await settle(tester);
        final pass = tester.getRect(find.byType(RawImage));
        expect(pass.width, greaterThanOrEqualTo(60));
        expect(pass.height, greaterThanOrEqualTo(30));
        expect(pass.right, lessThanOrEqualTo(320.1));
        for (final part in visibleWordRects(tester, code)) {
          expect(part.right, lessThanOrEqualTo(pass.left + .1));
        }
        await checkLinkFragments(tester, [pass], taps, ticket);
      },
    );
  }
}
