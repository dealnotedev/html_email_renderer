import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_fonts.dart';
import 'inbox_layout.dart';
import 'inbox_samples.dart';

void main() {
  for (final sample in inboxSamples()) {
    final id = sample.path.split('/').last;
    final html = readFixture('${sample.path}.html');
    final action = sample.action;
    for (final scroll in [false, true]) {
      final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
      for (final (width, scale) in inboxSizes) {
        testWidgets('$id in $reader at $width px with ${scale * 100}% text', (
          tester,
        ) async {
          await tester.binding.setSurfaceSize(Size(width.toDouble(), 480));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          HtmlRenderReport? report;
          final taps = <String>[];
          final config = HtmlRenderConfig(
            defaultFontFamily: htmlTestSans,
            userStyleSheet: inboxFonts,
            fontFamilyFallback: const [htmlTestSans],
            overflow: HtmlOverflowStrategy.fitToWidth,
            onRenderReport: (value) => report = value,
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
              width: width.toDouble(),
              textScale: scale.toDouble(),
              scrollable: !scroll,
            ),
          );
          await tester.pumpAndSettle();
          expect(report?.outcome, HtmlRenderOutcome.rendered);
          expect(report?.isPartial, isFalse);
          expect(report?.fitOverflow.horizontal, lessThan(.5));
          expect(
            report?.fitScale,
            closeTo(1, .001),
            reason: 'The layout can fit without shrinking body text',
          );
          checkInboxLayout(
            (text) => textRect(tester, text),
            id,
            width.toDouble(),
            controller,
          );
          expect(sample.markers.length, greaterThanOrEqualTo(2));
          for (final label in [...sample.markers, action]) {
            final found = await controller.find(label, caseSensitive: true);
            await tester.pumpAndSettle();
            expect(found.matchCount, 1, reason: label);
            final words = visibleWordRects(tester, label);
            for (final word in words) {
              expect(word.left, greaterThanOrEqualTo(-.5), reason: label);
              expect(word.right, lessThanOrEqualTo(width + .5), reason: label);
              expect(word.top, greaterThanOrEqualTo(-.5), reason: label);
              expect(word.bottom, lessThanOrEqualTo(480.5), reason: label);
            }
            if (label == action) {
              await checkLinkFragments(
                tester,
                words,
                taps,
                'https://example.test/$id',
              );
            }
          }
        });
      }
    }
  }
}
