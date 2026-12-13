import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  testWidgets('a tight line keeps its highlight off adjacent lines', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await pumpHtmlEmail(
      tester,
      '<div style="font:20px/12px sans-serif">Above<br>Find<br>Below</div>',
      controller: controller,
    );
    await tester.pumpAndSettle();
    expect((await controller.find('Find')).matchCount, 1);
    await tester.pumpAndSettle();
    final rect = controller.currentMatchRects.single;
    expect(rect.top, closeTo(12, 0.1));
    expect(rect.bottom, closeTo(24, 0.1));
    expect(rect.width, closeTo(textRect(tester, 'Find').width, 0.1));
  });

  for (final scroll in [false, true]) {
    testWidgets(
      'current match fragments follow navigation and detach (scroll: $scroll)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        const html =
            '<p>marker first</p><p style="text-align:right">marker last</p>';
        expect(controller.currentMatchRects, isEmpty);
        await tester.pumpWidget(
          htmlEmailTestHost(
            Padding(
              padding: const EdgeInsets.only(left: 23, top: 31),
              child: scroll
                  ? HtmlEmailScrollView(html: html, controller: controller)
                  : HtmlEmailView(html: html, controller: controller),
            ),
            scrollable: !scroll,
          ),
        );
        await tester.pumpAndSettle();
        expect((await controller.find('marker')).matchCount, 2);
        await tester.pumpAndSettle();
        final first = controller.currentMatchRects;
        expect(first.single, textRect(tester, 'marker'));
        expect(first.clear, throwsUnsupportedError);
        await controller.findNext();
        await tester.pumpAndSettle();
        expect(
          controller.currentMatchRects.single,
          textRect(tester, 'marker', occurrence: 1),
        );
        expect(first.single, textRect(tester, 'marker'));
        controller.clearFind();
        expect(controller.currentMatchRects, isEmpty);
        await controller.find('marker');
        await tester.pumpAndSettle();
        expect(controller.currentMatchRects, isNotEmpty);
        await tester.pumpWidget(const SizedBox());
        expect(controller.currentMatchRects, isEmpty);
      },
    );
  }
}
