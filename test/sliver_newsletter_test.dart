import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import 'support/hosts.dart';
import 'support/perf.dart';
import 'support/perf_budget.dart';
import 'support/synthetic_emails.dart';

void main() {
  testWidgets('planning adjacent fixed-height blocks scales with their count', (
    tester,
  ) async {
    Future<HtmlPerfSample> sample(int count) async {
      // Keep the combined run off screen. The first frame measures
      // planning independently of the cost of laying out its children.
      final html = syntheticFixedBlocks(count);
      return measure(
        'fixed',
        'plan',
        count,
        () async {
          await tester.pumpWidget(const SizedBox());
          HtmlRenderReport? report;
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailScrollView(
                html: html,
                config: HtmlRenderConfig(
                  onRenderReport: (value) => report = value,
                ),
              ),
              width: 375,
              scrollable: false,
            ),
          );
          await tester.pumpAndSettle();
          expect(report?.outcome, HtmlRenderOutcome.rendered);
          expect(report?.chunkCount, 51);
          expect(find.text('Row'), findsNothing);
          return report!.timings.build;
        },
        width: 375,
        runs: 3,
      );
    }

    final small = await sample(3000);
    final large = await sample(15000);
    debugPrint('Plan 3000 and 15000 blocks: ${small.median} → ${large.median}');
    expectScalesLinearly(small, large, sizeRatio: 5);
  }, tags: perfTag);

  testWidgets(
    'a wrapped digest builds nearby issues and reveals a distant link',
    (tester) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      HtmlRenderReport? report;
      final taps = <String>[];
      await tester.pumpWidget(
        htmlEmailTestHost(
          HtmlEmailScrollView(
            html: syntheticWrappedDigest(400),
            controller: controller,
            config: HtmlRenderConfig(
              onRenderReport: (value) => report = value,
              links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
            ),
          ),
          width: 375,
          scrollable: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(report?.outcome, HtmlRenderOutcome.rendered);
      expect(visibleWordRects(tester, 'Issue 0'), isNotEmpty);
      expect(
        find
            .textContaining('Issue ', findRichText: true, skipOffstage: false)
            .evaluate()
            .length,
        lessThan(30),
      );
      expect(report?.chunkCount, greaterThan(1));
      expect((await controller.find('Open report 399')).matchCount, 1);
      await tester.pumpAndSettle();
      await checkLinkFragments(
        tester,
        visibleWordRects(tester, 'Open report 399'),
        taps,
        'https://example.test/issue/399',
      );
    },
  );
}
