import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';
import 'support/semantics.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<HtmlEmailController> pump(
      WidgetTester tester,
      String html, {
      HtmlRenderConfig config = const HtmlRenderConfig(),
    }) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(
                  html: html,
                  controller: controller,
                  config: config,
                )
              : HtmlEmailView(
                  html: html,
                  controller: controller,
                  config: config,
                ),
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> expectCopy(
      WidgetTester tester,
      HtmlEmailController controller,
      String expected,
    ) async {
      final clipboard = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      expect(controller.selectedText, expected);
      expect(await controller.copySelection(), isTrue);
      expect(clipboard.single, {'text': expected});
    }

    testWidgets('$reader copies RTL receipt cells in reading order', (
      tester,
    ) async {
      const html =
          '<table dir="rtl" width="320">'
          '<tr><td>طلب</td><td dir="ltr">ID-102</td></tr>'
          '<tr><td>السعر</td><td dir="ltr">EUR 45</td></tr>'
          '</table>';
      final controller = await pump(tester, html);
      expect(
        textRect(tester, 'طلب').left,
        greaterThan(textRect(tester, 'ID-102').left),
      );
      expect(controller.selectAll(), isTrue);
      await tester.pump();
      await expectCopy(tester, controller, 'طلب\tID-102\nالسعر\tEUR 45');
    });

    testWidgets('$reader copies nested tables in their own direction', (
      tester,
    ) async {
      final controller = await pump(
        tester,
        '<table dir="rtl" width="320" cellspacing="0" cellpadding="0">'
        '<tr><td>تفاصيل</td><td>'
        '<table dir="ltr" cellspacing="0" cellpadding="0">'
        '<tr><td>Gate</td><td>12</td></tr></table>'
        '</td></tr><tr><td colspan="2" dir="ltr">After</td></tr></table>',
      );
      expect(controller.selectAll(), isTrue);
      await tester.pump();
      await expectCopy(tester, controller, 'تفاصيل\tGate\t12\nAfter');
    });

    testWidgets('$reader starts a new row after a spanning RTL cell', (
      tester,
    ) async {
      final controller = await pump(
        tester,
        '<table dir="rtl" width="320">'
        '<tr><td>الأول</td><td dir="ltr" rowspan="2">ID-102</td></tr>'
        '<tr><td>الثاني</td></tr></table>',
      );
      expect(controller.selectAll(), isTrue);
      await tester.pump();
      await expectCopy(tester, controller, 'الأول\tID-102\nالثاني');
    });

    testWidgets('$reader keeps a partial selection inside an RTL table cell', (
      tester,
    ) async {
      final controller = await pump(
        tester,
        '<table dir="rtl" width="320">'
        '<tr><td>طلب</td><td dir="ltr">ABC 123 XYZ</td></tr></table>',
      );
      final box = textRect(tester, '123');
      final gesture = await tester.startGesture(
        box.centerLeft + const Offset(1, 0),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(box.centerRight - const Offset(1, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      await expectCopy(tester, controller, '123');
    });

    testWidgets('$reader finds and activates a mixed direction link', (
      tester,
    ) async {
      final taps = <String>[];
      const url = 'https://orders.example.test/503';
      final controller = await pump(
        tester,
        '<table dir="rtl"><tr>'
        '<td><a href="$url">طلب <bdi dir="ltr">ID-503</bdi> جاهز</a></td>'
        '<td>اليوم</td></tr></table>',
        config: HtmlRenderConfig(
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      const label = 'طلب ID-503 جاهز';
      expect(linkNodes().single.label, label);
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pumpAndSettle();
      expect(taps, [url]);
      expect((await controller.find(label)).matchCount, 1);
      expect((await controller.find('ID-503', wholeWord: true)).matchCount, 1);
      await tester.pumpAndSettle();
      await tester.tapAt(textRect(tester, 'ID-503').center);
      await tester.pumpAndSettle();
      expect(taps, [url, url]);
      expect(controller.selectAll(), isTrue);
      await tester.pump();
      await expectCopy(tester, controller, '$label\tاليوم');
    });

    testWidgets('$reader omits hidden runs from a link label and copy', (
      tester,
    ) async {
      final controller = await pump(
        tester,
        '<p dir="rtl"><a href="https://orders.example.test/503">'
        'طلب <span style="visibility:hidden">secret</span>جاهز'
        '</a></p>',
        config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
      );
      expect(linkNodes().single.label, 'طلب جاهز');
      expect(controller.selectAll(), isTrue);
      await tester.pump();
      await expectCopy(tester, controller, 'طلب جاهز');
    });
  }
}
