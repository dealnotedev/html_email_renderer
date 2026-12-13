import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

const _responsive = '''
<style>
  .phone { display: none }
  @media(max-width: 480px) {
    .phone { display: block }
    .desktop { display: none }
  }
</style>
<p class="phone">Mobile 1234</p>
<p class="desktop">Desktop 9876</p>
''';

void main() {
  for (final scroll in [false, true]) {
    group(scroll ? 'scroll' : 'box', () {
      late HtmlEmailController controller;
      setUp(() => controller = HtmlEmailController());
      tearDown(() => controller.dispose());

      Future<void> show(
        WidgetTester tester,
        String html, {
        double width = 360,
        HtmlRenderConfig config = const HtmlRenderConfig(),
        Brightness brightness = Brightness.light,
      }) async {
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
            scrollable: !scroll,
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('copies the code shown at each width', (tester) async {
        final clipboard = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        for (final (width, code) in [
          (360.0, 'Mobile 1234'),
          (640.0, 'Desktop 9876'),
          (360.0, 'Mobile 1234'),
        ]) {
          await show(tester, _responsive, width: width);
          expect(renderedText(tester), code);
          expect(controller.plainText, 'Desktop 9876');
          expect(controller.layoutPlainText, code);
          expect(await controller.copyDocumentText(), isTrue);
          expect(clipboard.last, code);
        }
        expect(await controller.copyDocumentText(useLayout: false), isTrue);
        expect(clipboard.last, 'Desktop 9876');
      });

      testWidgets('copy follows the author scheme and user styles', (
        tester,
      ) async {
        const html = '''
<meta name="color-scheme" content="light dark">
<style>
  .night { display: none }
  @media(prefers-color-scheme: dark) {
    .night { display: block }
    .day { display: none }
  }
</style>
<p class="day">Day</p>
<p class="night">Night</p>
<p class="promo">Offer</p>
''';
        const config = HtmlRenderConfig(
          userStyleSheet:
              '@media(max-width:480px){.promo{display:none!important}}',
        );
        for (final (brightness, mode, text) in [
          (Brightness.light, HtmlEmailColorMode.auto, 'Day'),
          (Brightness.dark, HtmlEmailColorMode.auto, 'Night'),
          (Brightness.dark, HtmlEmailColorMode.original, 'Day'),
        ]) {
          await show(
            tester,
            html,
            brightness: brightness,
            config: config.copyWith(colorMode: mode),
          );
          expect(renderedText(tester), text);
          expect(controller.layoutPlainText, text);
          expect(controller.plainText, 'Day\n\nOffer');
        }
      });

      testWidgets('text uses the width after fallback gutters', (tester) async {
        const config = HtmlRenderConfig(
          fallbackHorizontalPadding: 16,
          overflow: HtmlOverflowStrategy.fitToWidth,
        );
        const body =
            '$_responsive<div>This paragraph has enough ordinary '
            'words to fill the available width of the message and wrap.</div>';
        await show(tester, body, config: config, width: 500);
        expect(renderedText(tester), startsWith('Mobile 1234'));
        expect(controller.layoutPlainText, startsWith('Mobile 1234'));
        await show(tester, body, config: config, width: 540);
        expect(renderedText(tester), startsWith('Desktop 9876'));
        expect(controller.layoutPlainText, startsWith('Desktop 9876'));
      });

      testWidgets('a pending message cannot copy the previous code', (
        tester,
      ) async {
        await show(tester, _responsive);
        expect(controller.layoutPlainText, 'Mobile 1234');
        final incoming = Completer<PreparedHtmlEmail>();
        await tester.pumpWidget(
          htmlEmailTestHost(
            scroll
                ? HtmlEmailScrollView.future(
                    future: incoming.future,
                    controller: controller,
                  )
                : HtmlEmailView.future(
                    future: incoming.future,
                    controller: controller,
                  ),
            scrollable: !scroll,
          ),
        );
        expect(controller.layoutPlainText, isEmpty);
        expect(await controller.copyDocumentText(), isFalse);
        incoming.complete(prepareHtmlEmailSync('<p>Incoming</p>'));
        await tester.pumpAndSettle();
        expect(controller.layoutPlainText, 'Incoming');
      });
    });
  }
}
