import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import 'links.dart';

void main() {
  testWidgets('taps different targets with the same label across screens', (
    tester,
  ) async {
    const html = '''
<base href="https://example.test/">
<p>Details</p>
<a href="one">De<b>tails</b></a>
<a href="hidden" style="display:none">Details</a>
<div style="height:900px"></div>
<a href="two" style="display:inline-block;padding:12px">Details</a>
<p><a href="three">Details</a></p>
''';
    final result = await _inspect(tester, html);
    expect(result, {
      'links': 3,
      'linksSampled': 3,
      'linksMissing': 0,
      'linksImageOnlyMissing': 0,
      'linksUnreachable': 0,
      'linksWrongTarget': 0,
      'linksTapped': 3,
    });
  });

  testWidgets('samples distinct destinations from the start, middle and end', (
    tester,
  ) async {
    final html =
        '''
<a href="https://example.test/0">Open</a>
<a href="https://example.test/0">Open</a>
<a href="#local">Back</a>
${[for (var i = 1; i < 11; i++) '<p><a href="https://example.test/$i">Open</a></p>'].join()}
''';
    final urls = <String>[];
    final result = await _inspect(tester, html, maxTaps: 3, urls: urls);
    expect(result['links'], 11);
    expect(result['linksSampled'], 3);
    expect(result['linksTapped'], 3);
    expect(urls, [
      'https://example.test/0',
      'https://example.test/5',
      'https://example.test/10',
    ]);
  });

  testWidgets('a linked image keeps repeated inline labels aligned', (
    tester,
  ) async {
    const html = '''
<p><a href="https://example.test/a">Open</a></p>
<p><a href="https://example.test/b">Open</a></p>
<a href="https://example.test/a"><img src="https://example.test/logo" height="32" width="32"></a>
<a href="https://example.test/c"><img src="https://example.test/icon" height="32" width="32"></a>
''';
    final result = await _inspect(tester, html);
    expect(result['links'], 3);
    expect(result['linksTapped'], 3);
  });

  testWidgets('buttons without semantics URLs are still actionable', (
    tester,
  ) async {
    const html = '''
<a href="relative" style="display:block">View <b>details</b></a>
<a href="https://example.test/path#top" style="display:inline-block">View details</a>
''';
    final result = await _inspect(tester, html);
    expect(result['linksTapped'], 2);
  });

  testWidgets('a narrow right-aligned button is tapped inside its border', (
    tester,
  ) async {
    const html = '''
<table width="100%"><tr><td align="right">
<a href="https://example.test/pay" style="display:block;width:78px;padding:9px;margin-left:auto">Pay</a>
</td></tr></table>''';
    final result = await _inspect(tester, html);
    expect(result['linksTapped'], 1);
  });

  testWidgets('reports absent, intercepted and misdirected links separately', (
    tester,
  ) async {
    const html = '<a href="https://example.test/go">Open</a>';
    final missing = await _inspect(tester, '<p>Open</p>', expected: html);
    expect(missing['linksMissing'], 1);
    final blocked = await _inspect(tester, html, block: true);
    expect(blocked['linksUnreachable'], 1);
    final wrong = await _inspect(
      tester,
      html,
      expected: '<a href="https://example.test/oops">Open</a>',
    );
    expect(wrong['linksWrongTarget'], 1);
  });

  testWidgets('a floated image is tapped on its tile, away from nearby text', (
    tester,
  ) async {
    const html = '''
<div><a href="https://example.test/icon"><img src="https://example.test/image" style="float:left" width="40" height="30"></a>
<a href="https://example.test/text">An adjacent text link</a></div>''';
    final result = await _inspect(tester, html);
    expect(result['linksTapped'], 2);
  });

  testWidgets(
    'an inner text link does not stand in for the outer table action',
    (tester) async {
      const html = '''
<a href="https://example.test/outer"><table width="100%">
<tr><td><a href="https://example.test/inner">Details</a></td></tr>
<tr><td>Pay invoice</td></tr>
</table></a>''';
      final result = await _inspect(tester, html);
      expect(result['linksTapped'], 2);
      expect(result['linksWrongTarget'], 0);
    },
  );

  testWidgets('flags omitted image actions separately from lost text', (
    tester,
  ) async {
    final result = await _inspect(
      tester,
      '<p>Content</p>',
      expected:
          '<a href="https://example.test/image"><img alt="" src="https://example.test/picture"></a>'
          '<a href="https://example.test/text">View</a>',
    );
    expect(result['linksMissing'], 2);
    expect(result['linksImageOnlyMissing'], 1);
  });
}

Future<Map<String, int>> _inspect(
  WidgetTester tester,
  String html, {
  String? expected,
  int maxTaps = 8,
  bool block = false,
  List<String>? urls,
}) async {
  final controller = HtmlEmailController();
  addTearDown(controller.dispose);
  final tapped = urls ?? <String>[];
  final config = HtmlRenderConfig(
    overflow: HtmlOverflowStrategy.fitToWidth,
    links: HtmlLinkCallbacks(onTap: (link) => tapped.add(link.url)),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: IgnorePointer(
              ignoring: block,
              child: HtmlEmailView(
                html: html,
                config: config,
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final analysis = analyzeHtmlEmail(
    expected ?? html,
    config: config,
    options: const HtmlAnalysisOptions(width: 320),
  );
  return inspectLinks(
    tester,
    controller,
    tapped,
    analysis.links,
    maxTaps: maxTaps,
  );
}
