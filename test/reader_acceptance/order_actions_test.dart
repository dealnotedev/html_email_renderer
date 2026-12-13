import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_fonts.dart';
import 'preview.dart';

void main() {
  final html = readFixture('reader_acceptance/order_actions.html');
  const preview = bool.fromEnvironment('HTML_EMAIL_RENDERER_ORDER_PREVIEWS');
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final (width, scale) in [(320, 1), (320, 2), (390, 2), (680, 1)]) {
      testWidgets('order in $reader at $width px with ${scale * 100}% text', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width.toDouble(), 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        final taps = <String>[];
        final config = HtmlRenderConfig(
          defaultFontFamily: htmlTestSans,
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
            scrollable: !scroll,
            width: width.toDouble(),
            textScale: scale.toDouble(),
          ),
        );
        await tester.pumpAndSettle();
        if (preview && !scroll) {
          await writeReaderPreview(
            tester,
            controller,
            'order-$width-${scale}x',
          );
        }

        Future<List<Rect>> reveal(String text) async {
          final result = await controller.find(text, caseSensitive: true);
          await tester.pumpAndSettle();
          expect(result.matchCount, 1, reason: text);
          return visibleWordRects(tester, text);
        }

        const identifier = 'МВ-2048-7163';
        final found = await controller.find(identifier, caseSensitive: true);
        await tester.pumpAndSettle();
        expect(found.matchCount, 1);
        expect(controller.currentMatchRects, isNotEmpty);
        expect(controller.layoutPlainText, contains(identifier));
        final prefix = visibleWordRects(tester, 'МВ-2048-');
        final suffix = visibleWordRects(tester, '7163');
        expect(suffix, hasLength(1), reason: 'Keep the last digits together');
        final id = [
          ...prefix,
          ...suffix,
        ].reduce((a, b) => a.expandToInclude(b));
        final price = textRect(tester, '4 890 ₽');
        expect(id.right, lessThan(price.left));
        expect(id.top, lessThan(price.bottom));
        expect(price.top, lessThan(id.bottom));
        await reveal('4 890 ₽');

        for (final (label, action) in [
          ('Подтвердить заказ', 'confirm'),
          ('Изменить адрес', 'edit'),
          ('Детали', 'details'),
          ('Помощь', 'help'),
        ]) {
          final words = await reveal(label);
          if (action == 'confirm') {
            final next = textRect(tester, 'Изменить адрес');
            for (final word in words) {
              expect(word.bottom, lessThan(next.top));
            }
          } else if (action == 'details') {
            final help = textRect(tester, 'Помощь');
            expect(words.first.right, lessThan(help.left));
            expect(words.first.bottom, greaterThan(help.top));
            expect(words.first.top, lessThan(help.bottom));
          }
          await checkLinkFragments(
            tester,
            words,
            taps,
            'https://shop.example.test/$action',
          );
        }
      });
    }
  }
}
