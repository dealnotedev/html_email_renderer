import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

class _FullWidthSection extends HtmlElementHandler {
  const _FullWidthSection();

  @override
  Set<String> get tags => const {'section'};

  @override
  bool get allowsFallbackPadding => false;

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      context.buildDefault(element);
}

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<void> resize(
      WidgetTester tester,
      String html,
      HtmlRenderConfig config, {
      required int wideInset,
    }) async {
      final view = scroll
          ? HtmlEmailScrollView(html: html, config: config)
          : HtmlEmailView(html: html, config: config);
      for (final (width, inset) in [
        (320.0, 16),
        (480.0, wideInset),
        (340.0, 16),
      ]) {
        await tester.pumpWidget(
          htmlEmailTestHost(view, width: width, scrollable: !scroll),
        );
        await tester.pumpAndSettle();
        expect(textRect(tester, 'Marker').left, inset, reason: 'width $width');
      }
    }

    const mediaRule = '@media(min-width:400px){div{padding-inline:24px}}';
    const containerRule =
        'body{container-type:inline-size}'
        '@container (min-width:400px){div{padding:0 24px}}';
    for (final (rules, author, user) in [
      ('user @media', '', mediaRule),
      ('author @container', containerRule, null),
      ('user @container', '', containerRule),
    ]) {
      testWidgets('$reader follows changes to spacing in $rules', (
        tester,
      ) async {
        final html = '<style>$author</style><div>Marker</div>';
        final config = HtmlRenderConfig(
          fallbackHorizontalPadding: 16,
          userStyleSheet: user,
        );
        await resize(tester, html, config, wideInset: 24);
      });
    }

    testWidgets('$reader honours a handler revealed by a container rule', (
      tester,
    ) async {
      const html =
          '<style>body{container-type:inline-size}'
          '@container (max-width:400px){section{display:none}}</style>'
          '<div>Marker</div><section>Banner</section>';
      const config = HtmlRenderConfig(
        fallbackHorizontalPadding: 16,
        handlers: [_FullWidthSection()],
      );
      await resize(tester, html, config, wideInset: 0);
    });
  }
}
