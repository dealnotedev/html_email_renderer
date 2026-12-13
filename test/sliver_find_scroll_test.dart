import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  testWidgets('scrolling a thread only reads chunks near the viewport', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    const count = 8000;
    final html = List.generate(
      count,
      (index) => '<p>Note $index from Sam.</p>',
    ).join();
    await tester.pumpWidget(
      htmlEmailTestHost(
        HtmlEmailScrollView(
          html: html,
          controller: controller,
          scrollController: scroll,
        ),
        width: 375,
        scrollable: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(SliverHtmlEmail.debugLastPlanChunks, count);
    Future<void> sample(
      String query,
      int hits, {
      bool truncated = false,
    }) async {
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      if (query.isNotEmpty) {
        await controller.find(query);
        await tester.pumpAndSettle();
      }
      final before = SliverHtmlEmail.debugFindSegmentsRead;
      final priorTail = SliverHtmlEmail.debugTailChunksRead;
      for (var i = 0; i < 36; i++) {
        scroll.jumpTo(scroll.offset + 56);
        await tester.pump(const Duration(milliseconds: 16));
      }
      final visits = SliverHtmlEmail.debugFindSegmentsRead - before;
      final reads = SliverHtmlEmail.debugTailChunksRead - priorTail;
      expect(controller.findResult.matchCount, hits);
      expect(controller.findResult.isTruncated, truncated);
      // About two paragraphs enter the viewport per step. Before the
      // change, each step read nearly all 8,000 chunks for the remaining
      // height and all 8,000 again for any active search.
      expect(reads, inInclusiveRange(1, 360));
      if (query.isEmpty) {
        expect(visits, 0);
      } else {
        expect(visits, inInclusiveRange(1, 360));
      }
      if (query == 'Note') {
        await tester.pumpAndSettle();
        expect(controller.currentMatchRects, isEmpty);
        expect(controller.debugHighlightRects.matches, isNotEmpty);
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(controller.currentMatchRects.single, textRect(tester, 'Note'));
      }
      controller.clearFind();
    }

    await sample('', 0);
    await sample('Missing', 0);
    await sample('Note', count);
    // Two hits per paragraph exceed the document's search limit.
    await sample('o', 10000, truncated: true);
  });

  testWidgets(
    'returning from the end retains measured rows and refreshed highlights',
    (tester) async {
      final controller = HtmlEmailController();
      final scroll = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      final html = '<div style="line-height:24px">Note</div>' * 200;
      await tester.pumpWidget(
        htmlEmailTestHost(
          HtmlEmailScrollView(
            html: html,
            controller: controller,
            scrollController: scroll,
          ),
          width: 375,
          scrollable: false,
        ),
      );
      await tester.pumpAndSettle();
      final result = await controller.find(
        'Note',
        caseSensitive: true,
        wholeWord: true,
      );
      expect(result.matchCount, 200);
      await tester.pumpAndSettle();
      final end = 200 * 24 - scroll.position.viewportDimension;
      for (final offset in [end, end - 720, 0.0, end / 2, end, 0.0]) {
        scroll.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(scroll.position.maxScrollExtent, closeTo(end, .01));
        expect(controller.findResult, result);
        expect(controller.currentMatchRects.isNotEmpty, offset == 0);
      }
      final previous = controller.findPrevious();
      await tester.pumpAndSettle();
      expect((await previous).currentIndex, 199);
      expect(
        controller.currentMatchRects.single.bottom,
        lessThanOrEqualTo(scroll.position.viewportDimension),
      );
    },
  );
}
