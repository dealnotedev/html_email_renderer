import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  for (final scroll in [false, true]) {
    testWidgets(
      'find follows a relative span within one match (scroll: $scroll)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        const html =
            '<div>Start<span style="position:relative;left:22px;top:5px">Shift</span></div>'
            '<div>After</div>';
        await tester.pumpWidget(
          htmlEmailTestHost(
            scroll
                ? HtmlEmailScrollView(html: html, controller: controller)
                : HtmlEmailView(html: html, controller: controller),
            scrollable: !scroll,
          ),
        );
        await tester.pumpAndSettle();

        // The span moves in paint. Its neighbours keep their layout positions.
        final start = textRect(tester, 'Start');
        final shift = textRect(tester, 'Shift').shift(const Offset(22, 5));
        expect((await controller.find('StartShift')).matchCount, 1);
        await tester.pumpAndSettle();
        expect(controller.currentMatchRects, [start, shift]);
        expect((await controller.find('Shift')).matchCount, 1);
        await tester.pumpAndSettle();
        expect(controller.currentMatchRects, [shift]);
      },
    );

    testWidgets(
      'find centres the shifted word when revealing it (scroll: $scroll)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        const html =
            '<div style="height:840px"></div>'
            '<div style="height:120px">Before <span style="position:relative;top:45px">Target</span></div>'
            '<div style="height:840px">After</div>';
        final viewport = GlobalKey();
        final reader = scroll
            ? HtmlEmailScrollView(html: html, controller: controller)
            : SingleChildScrollView(
                child: HtmlEmailView(html: html, controller: controller),
              );
        await tester.pumpWidget(
          htmlEmailTestHost(
            SizedBox(key: viewport, height: 300, child: reader),
            scrollable: false,
          ),
        );
        await tester.pumpAndSettle();
        final result = controller.find('Target');
        await tester.pumpAndSettle();
        expect((await result).matchCount, 1);
        final center = tester.getCenter(find.byKey(viewport));
        final target = textRect(tester, 'Target').shift(const Offset(0, 45));
        expect(target.center.dy, closeTo(center.dy, 1));
        expect(controller.currentMatchRects, [target]);
      },
    );
  }
}
