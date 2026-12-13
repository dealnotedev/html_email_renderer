import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  test(
    'var() defers checking known values without hiding unknown properties',
    () {
      final analysis = analyzeHtmlEmail('''
<style>.card { color: var(--text); clip-path: var(--shape) }</style>
<p class="card">Body</p>
''');
      expect(analysis.unsupportedFeatures, const [
        HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssProperty,
          'clip-path',
          1,
        ),
      ]);
    },
  );

  testWidgets(
    'reports automatic grid repeats but keeps numeric repeats and line names',
    (tester) async {
      const html = '''
<style>
.tiles { grid-template-columns: repeat(auto-fill, minmax(90px, 1fr)) }
.list { grid-template: auto / REPEAT( AUTO-FIT, 100px) }
.fixed { grid-template-columns: repeat(2, minmax(0, 1fr)) }
.named { grid-template: auto / [auto-fit] 1fr [auto-fill] 1fr }
</style>
<div style="display:grid; grid-template-columns:repeat(auto-fit, minmax(var(--min, 80px), 1fr))">
<p>Tile</p></div>
''';
      const expected = [
        HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'grid-template-columns',
          2,
        ),
        HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'grid-template',
          1,
        ),
      ];
      expect(analyzeHtmlEmail(html).unsupportedFeatures, expected);
      final reports = <HtmlRenderReport>[];
      await pumpHtmlEmail(
        tester,
        html,
        config: HtmlRenderConfig(onRenderReport: reports.add),
      );
      expect(reports.single.unsupportedFeatures, expected);
      expect(renderedText(tester), 'Tile');
    },
  );

  testWidgets('ignored selectors report their syntax without sender data', (
    tester,
  ) async {
    const html = '''
<style>
[data-code="private"]::before, .kept { content:"secret" }
.private:before { content: "data" }
#private:hover { color: blue }
#private::unknown-user { color: red }
input::-webkit-private { color: green }
#one#two, p:not(:hover), a[href="https://example.test/:focus"] { color: black }
</style><p class="kept">Body</p>
''';
    const expected = [
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssSelector,
        '::before',
        2,
      ),
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssSelector,
        ':hover',
        1,
      ),
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssSelector,
        'invalid-list',
        1,
      ),
    ];
    expect(analyzeHtmlEmail(html).unsupportedFeatures, expected);
    final reports = <HtmlRenderReport>[];
    await pumpHtmlEmail(
      tester,
      html,
      config: HtmlRenderConfig(onRenderReport: reports.add),
    );
    expect(reports.single.unsupportedFeatures, expected);
  });

  test('caption-side distinguishes supported values from rejected values', () {
    final analysis = analyzeHtmlEmail('''
<style>table { caption-side: bottom } caption { caption-side: top }</style>
<table><caption style="caption-side: inline-end">Totals</caption>
<tr><td>42</td></tr></table>
''');
    expect(analysis.unsupportedFeatures, const [
      HtmlUnsupportedFeature(
        HtmlUnsupportedFeatureKind.cssValue,
        'caption-side',
        1,
      ),
    ]);
  });

  test('reports only containers and faces the static parser cannot use', () {
    final analysis = analyzeHtmlEmail('''
<style>
@container card (min-width: 400px) {
  @font-face { font-family: Nested; src: url(hidden.ttf) }
}
@container card (min-height: 40px) { p { color: red } }
@container style(--theme: dark) { p { color: blue } }
@font-face { font-family: Local; src: local("Secret") }
@font-face { font-family: Broken; src: url(unreadable) format("svg") }
@font-face { font-family: Empty }
@font-face { font-family: Custom; src: url(a) tech(color-COLRv1) }
@font-face { font-family: Valid; src: local("First"), url(fallback) format("WOFF2") }
</style><p>Text</p>
''');
    expect(analysis.unsupportedFeatures, const [
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.atRule, 'font-face', 5),
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.atRule, 'container', 2),
    ]);
  });

  test('mixed container queries only count when no branch can match', () {
    final analysis = analyzeHtmlEmail('''
<style>
@container (width > 1px) and style(--color: red) { p { color: red } }
@container (width > 1px) or style(--color: blue) { p { color: blue } }
@container not ((width > 1px) or (unknown: 0)) { p { color: red } }
@container not ((width > 1px) and (unknown: 0)) { p { color: blue } }
</style><p>Body</p>
''');
    expect(analysis.unsupportedFeatures, const [
      HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.atRule, 'container', 2),
    ]);
  });

  testWidgets('parsed font faces and width containers are supported', (
    tester,
  ) async {
    const html = '''
<style>
@font-face { font-family: Brand; src: url("cid:font") format("truetype") }
.card { container-type: inline-size }
@container (width <= 360px) { .wide { display:none } }
</style>
<div class="card"><p class="wide">Desktop</p><p>Body</p></div>
''';
    expect(analyzeHtmlEmail(html).unsupportedFeatures, isEmpty);
    final reports = <HtmlRenderReport>[];
    await pumpHtmlEmail(
      tester,
      html,
      width: 320,
      config: HtmlRenderConfig(onRenderReport: reports.add),
    );
    expect(reports.single.unsupportedFeatures, isEmpty);
    expect(renderedText(tester), 'Body');
  });
}
