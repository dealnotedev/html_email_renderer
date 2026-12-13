import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  testWidgets('box report combines stylesheet and inline CSS diagnostics', (
    tester,
  ) async {
    const html =
        '<style>p { transition: none; width: banana }</style>'
        '<body style="clip-path: none">'
        '<p style="transition: none; width: banana">First</p>'
        '<p style="transition: none; width: banana">Second</p>'
        '<p style="--brand: red; mso-hide: all; -webkit-custom: x">Third</p>'
        '<script>ignored()</script></body>';
    final reports = <HtmlRenderReport>[];
    await pumpHtmlEmail(
      tester,
      html,
      config: HtmlRenderConfig(onRenderReport: reports.add),
    );
    final features = reports.single.unsupportedFeatures;
    expect(features, const [
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssProperty,
        'transition',
        3,
      ),
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssProperty,
        'clip-path',
        1,
      ),
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.cssValue, 'width', 3),
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.element, 'script', 1),
    ]);
    expect(features, analyzeHtmlEmail(html).unsupportedFeatures);
    expect(features.clear, throwsUnsupportedError);
  });

  testWidgets('sliver counts offscreen styles without building their chunks', (
    tester,
  ) async {
    final html =
        '${'<p>Before</p>' * 150}'
        '<p style="clip-path: none; color: notacolor">Offscreen</p>'
        '${'<p>After</p>' * 50}';
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      htmlEmailTestHost(
        HtmlEmailScrollView(
          html: html,
          config: HtmlRenderConfig(onRenderReport: reports.add),
        ),
        scrollable: false,
      ),
    );
    await tester.pumpAndSettle();
    final first = reports.single;
    expect(first.chunkCount, greaterThan(150));
    expect(first.contentSize, isNull);
    final text = find.text(
      'Offscreen',
      findRichText: true,
      skipOffstage: false,
    );
    expect(text, findsNothing);
    expect(first.unsupportedFeatures, const [
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssProperty,
        'clip-path',
        1,
      ),
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.cssValue, 'color', 1),
    ]);
    await tester.scrollUntilVisible(text, 400);
    await tester.pumpAndSettle();
    expect(text, findsOneWidget);
    expect(reports.last.unsupportedFeatures, first.unsupportedFeatures);
    expect(
      first.unsupportedFeatures,
      analyzeHtmlEmail(html).unsupportedFeatures,
    );
  });

  testWidgets(
    'cached reports keep the analysis opt-out and parser facts separate',
    (tester) async {
      final document = HtmlEmailParser().parse(
        '<style>p { clip-path: none }</style><p style="width: banana">Text</p>',
      );
      const options = HtmlAnalysisOptions(inlineCssDiagnostics: false);
      final stylesheet = analyzeParsedEmail(document, options: options);
      expect(stylesheet.unsupportedFeatures, const [
        HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssProperty,
          'clip-path',
          1,
        ),
      ]);
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        htmlEmailTestHost(
          HtmlEmailView.document(
            document: document,
            config: HtmlRenderConfig(onRenderReport: reports.add),
          ),
        ),
      );
      final features = reports.single.unsupportedFeatures;
      expect(features, [
        ...stylesheet.unsupportedFeatures,
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'width',
          1,
        ),
      ]);
      expect(analyzeParsedEmail(document).unsupportedFeatures, features);
      expect(
        analyzeParsedEmail(document, options: options).unsupportedFeatures,
        stylesheet.unsupportedFeatures,
      );
      expect(
        document.facts.unsupportedFeatures,
        stylesheet.unsupportedFeatures,
      );
    },
  );
}
