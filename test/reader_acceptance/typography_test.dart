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
      String content, {
      double width = 320,
      double scale = 1,
      HtmlEmailController? controller,
    }) async {
      final taps = <String>[];
      final config = HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      final html =
          '<div style="font-size:16px;line-height:24px">$content</div>';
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

    for (final align in ['text-top', 'text-bottom', 'middle']) {
      testWidgets(
        '$reader aligns a $align icon with its label beside a price',
        (tester) async {
          await showMessage(
            tester,
            'Tax <span style="font-size:40px;line-height:44px">42</span>'
            '<img src="$kEncoded4By2Png" style="vertical-align:$align" '
            'width="16" height="8">',
          );
          await settle(tester);
          final icon = tester.getRect(find.byType(RawImage));
          final label = textRect(tester, 'Tax');
          final delta = switch (align) {
            'text-top' => icon.top - label.top,
            'text-bottom' => icon.bottom - label.bottom,
            _ => icon.center.dy - label.center.dy,
          };
          expect(delta, closeTo(0, 1));
        },
      );
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$reader reserves space for text inside a zero-size wrapper at $scale',
        (tester) async {
          const url = 'https://example.test/order';
          final taps = await showMessage(
            tester,
            '<div style="font-size:0;line-height:0">'
            '<span style="font-size:16px;line-height:24px">Order</span> '
            '<a href="$url" style="font-size:16px;line-height:24px">Open</a>'
            '</div><div>Total</div>',
            scale: scale,
          );
          final link = textRect(tester, 'Open');
          expect(
            textRect(tester, 'Total').top - link.top,
            closeTo(24 * scale, .5),
          );
          await checkLinkFragments(tester, [link], taps, url);
        },
      );
    }

    for (final content in ['&nbsp;', '<br>']) {
      testWidgets('$reader respects the height of a $content spacer', (
        tester,
      ) async {
        await showMessage(
          tester,
          '<div>Name</div>'
          '<div style="font-size:0;line-height:18px">$content</div>'
          '<div style="font-size:0;line-height:0">$content</div>'
          '<div>Address</div>',
        );
        expect(
          textRect(tester, 'Address').top - textRect(tester, 'Name').top,
          closeTo(42, .5),
        );
      });
    }

    testWidgets(
      '$reader ignores source spaces before a break in a centered label',
      (tester) async {
        await showMessage(
          tester,
          '<div style="text-align:center"><b>Code </b>\n<br>'
          '<span>Room</span></div>',
        );
        final code = textRect(tester, 'Code');
        final room = textRect(tester, 'Room');
        expect(code.center.dx, closeTo(room.center.dx, .5));
        expect(room.top - code.top, closeTo(24, .5));
        expect(renderedText(tester), 'Code\nRoom');
      },
    );

    testWidgets('$reader wraps a tracking link beside an inline icon', (
      tester,
    ) async {
      const url = 'https://example.test/track';
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      final taps = await showMessage(
        tester,
        '<img src="$kEncoded4By2Png" width="16" height="8"> ID '
        '<a href="$url" style="word-break:break-all">AB123456</a>',
        width: 144,
        controller: controller,
      );
      await settle(tester);
      expect((await controller.find('AB123456')).matchCount, 1);
      await tester.pumpAndSettle();
      final first = textRect(tester, 'A');
      final last = textRect(tester, '6');
      expect(first.top, closeTo(textRect(tester, 'ID').top, .5));
      expect(last.top - first.top, closeTo(24, .5));
      await checkLinkFragments(tester, [first, last], taps, url);
    });

    testWidgets(
      '$reader keeps an intentional blank line in a zero-size footer',
      (tester) async {
        await showMessage(
          tester,
          '<div>Contact</div><div style="font-size:0;line-height:0">'
          '<span style="font-size:12px;line-height:20px">&nbsp;</span>'
          '</div><div>Address</div>',
        );
        expect(
          textRect(tester, 'Address').top - textRect(tester, 'Contact').top,
          closeTo(44, .5),
        );
      },
    );

    testWidgets('$reader aligns a signature after nested line breaks', (
      tester,
    ) async {
      const url = 'https://example.test/help';
      final taps = await showMessage(
        tester,
        '<b>Regards, </b><span><br></span>\n'
        '<a href="$url">   Support <b> team </b> </a><br>  Office',
      );
      final first = textRect(tester, 'Regards');
      final name = textRect(tester, 'Support');
      final office = textRect(tester, 'Office');
      expect(name.left, closeTo(first.left, .5));
      expect(office.left, closeTo(first.left, .5));
      expect(name.top - first.top, closeTo(24, .5));
      expect(office.top - name.top, closeTo(24, .5));
      expect(textRect(tester, 'team').left - name.right, closeTo(16, .5));
      await checkLinkFragments(
        tester,
        [name, textRect(tester, 'team')],
        taps,
        url,
      );
    });
  }
}
