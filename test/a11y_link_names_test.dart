import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';
import 'support/semantics.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<void> pump(
      WidgetTester tester,
      String html,
      HtmlRenderConfig config,
    ) async {
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(html: html, config: config)
              : HtmlEmailView(html: html, config: config),
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('$reader uses the referenced image alt before the link label', (
      tester,
    ) async {
      const url = 'https://travel.example.test/pass/801';
      const html =
          '<a href="$url" aria-labelledby="pass" aria-label="Open item">'
          '<img id="pass" alt="Download boarding pass" width="240" height="60" '
          'src="https://travel.example.test/banner.png"></a>';
      final taps = <String>[];
      final config = HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      await pump(tester, html, config);
      final link = linkNodes().single.getSemanticsData();
      expect(link.label, 'Download boarding pass');
      expect(link.hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel('Download boarding pass'));
      await tester.pumpAndSettle();
      expect(taps, [url]);
    });

    testWidgets(
      '$reader exposes the named link only while its quote is expanded',
      (tester) async {
        const url = 'https://travel.example.test/check-in';
        const html =
            '''
<p>See the previous message.</p>
<blockquote type="cite">
  <span id="flight" aria-hidden="true">
    <img src="cid:arrow" role="presentation" alt="arrow">
    <img src="cid:badge" title="Decoration" alt="">
    <img src="cid:plane" aria-labelledby="flight" aria-label="Flight" alt="plane"><b>801</b>
  </span>
  <a href="$url" aria-labelledby="action flight">
    <strong id="action">Check in</strong>
  </a>
</blockquote>''';
        final taps = <String>[];
        final config = HtmlRenderConfig(
          quotedText: const HtmlQuotedTextConfig(
            collapse: HtmlQuoteCollapse.all,
            showLabel: 'Show history',
            hideLabel: 'Hide history',
          ),
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        );
        await pump(tester, html, config);
        expect(linkNodes(), isEmpty);
        tester.semantics.performAction(
          find.semantics.byLabel('Show history'),
          SemanticsAction.expand,
        );
        await tester.pumpAndSettle();
        expect(linkNodes().single.label, 'Check in Flight 801');
        tester.semantics.tap(find.semantics.byLabel('Check in Flight 801'));
        await tester.pumpAndSettle();
        expect(taps, [url]);
        tester.semantics.performAction(
          find.semantics.byLabel('Hide history'),
          SemanticsAction.collapse,
        );
        await tester.pumpAndSettle();
        expect(linkNodes(), isEmpty);
      },
    );
  }
}
