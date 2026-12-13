// Optional side-by-side previews for capture with adb on a wide emulator.
// Keep the browser on the reviewed offline fixtures used in the parity tests.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'platform_reader.dart';

const _samples = [
  'calendar_invite',
  'studio_invoice',
  'rail_ticket',
  'split_dispatch',
  'book_digest',
  'grocery_swap',
  'receipt',
  'appointment_rtl',
  'payment_ja',
  'gift_card',
  'code_review',
  'gmail_reply',
  'data_balance',
  'library_due',
  'price_watch',
  'recipe_letter',
];

// Unlike the action tests, leave the reference at the top of the message.
const _probe = r'''
(() => {
  const id = document.querySelector('meta[name=sample]')?.content;
  if (!id || document.readyState !== 'complete' ||
      [...document.images].some(image => !image.complete) ||
      document.fonts.status !== 'loaded') return '';
  return JSON.stringify({id, label: document.links[0].innerText.trim()});
})()
''';

Widget _pane(String title, Widget reader) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    SizedBox(
      height: 48,
      child: Center(
        child: Text(
          title,
          style: const TextStyle(
            inherit: false,
            color: Color(0xff1d354c),
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    SizedBox(
      width: 320,
      height: 1000,
      child: ColoredBox(color: const Color(0xffffffff), child: reader),
    ),
  ],
);

Widget _preview(WebViewController web, Widget reader) => WidgetsApp(
  debugShowCheckedModeBanner: false,
  color: const Color(0xffeef3f7),
  builder: (context, child) => ColoredBox(
    color: const Color(0xffeef3f7),
    child: SafeArea(
      child: MediaQuery.withNoTextScaling(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _pane('Android WebView', WebViewWidget(controller: web)),
            const SizedBox(width: 16),
            _pane('Flutter', reader),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('preview each email at 320 px', (tester) async {
    final web = await createBrowser();
    for (final id in _samples) {
      final source = await rootBundle.loadString('fixtures/$id.html');
      final html = document(source, id);
      HtmlRenderReport? report;
      await tester.pumpWidget(
        _preview(
          web,
          HtmlEmailScrollView(
            key: ValueKey(id),
            html: html,
            config: HtmlRenderConfig(
              baseFontSize: 16,
              overflow: HtmlOverflowStrategy.fitToWidth,
              colorMode: HtmlEmailColorMode.original,
              selection: const HtmlSelectionConfig(enabled: false),
              onRenderReport: (value) => report = value,
            ),
          ),
        ),
      );
      final browser = await reference(tester, web, id, html, probe: _probe);
      await tester.pumpAndSettle();
      expect(report?.outcome, HtmlRenderOutcome.rendered, reason: id);
      expect(report?.isPartial, isFalse, reason: id);
      final label = browser['label'] as String;
      expect(label, isNotEmpty, reason: id);
      final viewport = tester.getRect(find.byType(HtmlEmailScrollView));
      final action = textBounds(tester, label).selection;
      expect(viewport.size, const Size(320, 1000));
      expect(viewport.intersect(action), action, reason: id);

      // Let Android composite the WebView texture before the capture window.
      await tester.pump(const Duration(milliseconds: 250));
      debugPrint('READER_PREVIEW $id');
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      debugPrint('READER_PREVIEW_END $id');
    }
  });
}
