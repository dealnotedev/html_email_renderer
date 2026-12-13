import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/hosts.dart';

Future<HtmlEmailController> _open(
  WidgetTester tester,
  bool sliver,
  String history, {
  HtmlQuotedTextConfig quotes = const HtmlQuotedTextConfig(),
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(const Size(320, 480));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = HtmlEmailController();
  addTearDown(controller.dispose);
  final config = HtmlRenderConfig(
    overflow: HtmlOverflowStrategy.fitToWidth,
    quotedText: quotes,
  );
  await tester.pumpWidget(
    htmlEmailTestHost(
      sliver
          ? HtmlEmailScrollView(
              html: history,
              controller: controller,
              config: config,
            )
          : HtmlEmailView(
              html: history,
              controller: controller,
              config: config,
            ),
      width: 320,
      textScale: textScale,
      scrollable: !sliver,
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  final history =
      '<p>Notes</p>'
      '<div class="gmail_signature">Archive team<br>London</div>'
      '<blockquote type="cite">${'<div>Past reply</div>' * 12}</blockquote>'
      '${'<p>Meeting notes</p>' * 28}'
      '<p>Open items</p>'
      '${'<p>Upcoming work</p>' * 32}';
  const quotes = HtmlQuotedTextConfig(
    collapse: HtmlQuoteCollapse.all,
    collapseSignatures: true,
  );
  for (final sliver in [false, true]) {
    final reader = sliver ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final search in [false, true]) {
      final method = search ? 'finding a reply' : 'scrolling';
      testWidgets('$reader keeps the visible reply in place after $method', (
        tester,
      ) async {
        final controller = await _open(tester, sliver, history, quotes: quotes);
        expect(controller.quotedText.sections, hasLength(2));
        final toggles = find.byType(HtmlQuoteToggle);
        expect(tester.getSemantics(toggles.first).label, 'Show signature');
        expect(tester.getSemantics(toggles.last).label, 'Show quoted text');
        if (search) {
          expect((await controller.find('Open items')).matchCount, 1);
        } else {
          final distance = textRect(tester, 'Open items').top - 235;
          await tester.dragFrom(const Offset(160, 400), Offset(0, -distance));
        }
        await tester.pumpAndSettle();
        final start = visibleWordRects(tester, 'Open items').first.top;
        expect(tester.getRect(toggles.last).bottom, lessThan(0));
        controller.quotedText.expandAll();
        await tester.pumpAndSettle();
        expect(textRect(tester, 'Open items').top, closeTo(start, 1));
        controller.quotedText.collapseAll();
        await tester.pumpAndSettle();
        expect(textRect(tester, 'Open items').top, closeTo(start, 1));
        expect((await controller.find('Archive team')).matchCount, 0);
      });
    }
    testWidgets(
      '$reader respects scrolling started while expanding earlier replies',
      (tester) async {
        final controller = await _open(tester, sliver, history, quotes: quotes);
        final scrollable = Scrollable.of(
          tester.element(find.byType(HtmlQuoteToggle).first),
          axis: Axis.vertical,
        );
        final position = scrollable.position;
        position.jumpTo(610);
        await tester.pumpAndSettle();
        controller.quotedText.expandAll();
        position.jumpTo(710);
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(710, 1));
      },
    );
    testWidgets('$reader keeps the original reply readable after expansion', (
      tester,
    ) async {
      var history = '<div>Schedule</div>';
      for (var i = 0; i < 8; ++i) {
        history =
            '<div>Reply $i</div>'
            '<blockquote type="cite">$history</blockquote>';
      }
      history = '${'<p>Meeting notes</p>' * 28}$history';
      final controller = await _open(tester, sliver, history);
      expect(controller.quotedText.sections, hasLength(1));
      expect((await controller.find('Reply 7')).matchCount, 1);
      await tester.pumpAndSettle();
      final toggle = find.byType(HtmlQuoteToggle);
      final top = tester.getTopLeft(toggle).dy;
      expect(top, greaterThanOrEqualTo(0));
      expect(tester.getBottomLeft(toggle).dy, lessThanOrEqualTo(480));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(toggle).dy, closeTo(top, 1));
      expect(
        tester
            .getSemantics(toggle)
            .getSemanticsData()
            .hasAction(SemanticsAction.collapse),
        isTrue,
      );
      expect((await controller.find('Schedule')).matchCount, 1);
      await tester.pumpAndSettle();
      final original = visibleWordRects(tester, 'Schedule');
      expect(original, hasLength(1));
      expect(original.single.width, greaterThan(100));
    });
    testWidgets('$reader can read the original RTL quote with large text', (
      tester,
    ) async {
      var reply = '<div>פגישה</div>';
      for (var i = 0; i < 12; ++i) {
        reply =
            '<div>תשובה $i</div>'
            '<blockquote type="cite" dir="rtl" style="margin:0 20px 0 0;padding-right:12px;border-right:1px solid gray">$reply</blockquote>';
      }
      final controller = await _open(tester, sliver, reply, textScale: 2);
      controller.quotedText.expandAll();
      await tester.pumpAndSettle();
      expect((await controller.find('פגישה')).matchCount, 1);
      await tester.pumpAndSettle();
      final original = visibleWordRects(tester, 'פגישה').single;
      expect(original.width, greaterThan(120));
      expect(original.right, lessThan(300));
      expect(original.left, greaterThan(0));
    });
  }
}
