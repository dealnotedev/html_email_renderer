import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import 'extended_samples.dart';

void main() {
  for (final MapEntry(key: id, value: sample) in extendedSamples.entries) {
    final html = readFixture('reader_acceptance/$id.html');
    for (final scroll in [false, true]) {
      final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
      for (final (width, scale) in [
        for (final width in [320.0, 360.0, 390.0, 430.0, 680.0]) (width, 1.0),
        (320.0, 2.0),
      ]) {
        final suffix = scale == 1 ? '' : ' with 200% text';
        testWidgets('$id in $reader at ${width.toInt()} px$suffix', (
          tester,
        ) async {
          if (scale > 1) {
            await tester.binding.setSurfaceSize(Size(width, 480));
            addTearDown(() => tester.binding.setSurfaceSize(null));
          }
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          final taps = <String>[];
          final config = HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.fitToWidth,
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          );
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
              width: width,
              textScale: scale,
              scrollable: !scroll,
            ),
          );
          await tester.pumpAndSettle();
          final screen = Rect.fromLTWH(
            0,
            0,
            width,
            tester.getSize(find.byType(Scaffold)).height,
          ).inflate(0.1);

          switch (id) {
            case 'shop_offer':
              final pack = textRect(tester, 'Daypack');
              final bottle = textRect(tester, 'Bottle');
              if (width <= 480) {
                expect(bottle.top, greaterThan(pack.bottom));
              } else {
                expect(bottle.left, greaterThan(pack.right));
                expect(bottle.top, closeTo(pack.top, 1));
              }
            case 'delivery_he':
              // The Latin tracking ID reads left to right inside Hebrew.
              expect(
                textRect(tester, 'IL').right,
                lessThan(textRect(tester, '0842').left),
              );
            case 'payment_ja':
              expect(
                textRect(tester, '￥3,240').left,
                greaterThan(textRect(tester, '合計').right),
              );
            case 'project_thread':
              expect(
                textRect(tester, sample.label).top,
                greaterThan(screen.bottom),
              );
          }

          for (final marker in [...sample.visible, sample.label]) {
            final found = await controller.find(marker, caseSensitive: true);
            await tester.pumpAndSettle();
            expect(found.matchCount, 1, reason: marker);
            final words = visibleWordRects(tester, marker);
            expect(words, isNotEmpty, reason: marker);
            for (final word in words) {
              expect(screen.intersect(word), word, reason: marker);
            }
          }
          await checkLinkFragments(
            tester,
            visibleWordRects(tester, sample.label),
            taps,
            sample.url,
          );
        });
      }
    }
  }
}
