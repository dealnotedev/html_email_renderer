// HtmlRenderConfig.maxLayoutNesting: tables, display:table boxes and flex
// rows nested deeper than the budget are rendered as plain block flow, so
// their content survives while layout cost stays bounded.

import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/src/rendering/layout/css_table/render_css_table.dart';

import 'support/perf_budget.dart';

String _nestedTables(int depth) {
  var html = 'Leaf';
  for (var i = depth - 1; i >= 0; i--) {
    html =
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td style="background:#eeeeee">A$i</td><td>$html</td></tr></table>';
  }
  return html;
}

String _nestedCssTables(int depth) {
  var html = 'Leaf';
  for (var i = depth - 1; i >= 0; i--) {
    html =
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:30%">A$i</div>'
        '<div style="display:table-cell;width:70%">$html</div></div>';
  }
  return html;
}

String _nestedFlexRows(int depth) {
  var html = 'Leaf';
  for (var i = depth - 1; i >= 0; i--) {
    html =
        '<div style="display:flex"><div style="flex:1">A$i</div>'
        '<div style="flex:3">$html</div></div>';
  }
  return html;
}

const _gradientText =
    'background:linear-gradient(red,blue);-webkit-background-clip:text;'
    'color:transparent';

Widget _host(String html, HtmlRenderConfig config, {double width = 800}) =>
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    );

Rect _rect(WidgetTester tester, String text) => tester.getRect(
  find.textContaining(RegExp('^$text\$'), findRichText: true).first,
);

void main() {
  test('maxLayoutNesting defaults to 32 and survives copyWith', () {
    const config = HtmlRenderConfig();
    expect(config.maxLayoutNesting, 32);
    expect(config.copyWith(maxLayoutNesting: 4).maxLayoutNesting, 4);
    expect(config.copyWith(baseFontSize: 16).maxLayoutNesting, 32);
    expect(
      () => HtmlRenderConfig(maxLayoutNesting: 0),
      throwsA(isA<AssertionError>()),
    );
  });

  testWidgets('tables deeper than the budget stack their cells', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _nestedTables(5),
        const HtmlRenderConfig(
          selection: HtmlSelectionConfig(enabled: false),
          maxLayoutNesting: 3,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // Three levels keep their grid; the two deeper tables are block flow.
    expect(find.byType(CssTable), findsNWidgets(3));
    for (var i = 0; i < 5; i++) {
      expect(find.textContaining('A$i', findRichText: true), findsWidgets);
    }
    // Inside the budget, a cell's neighbour sits beside it.
    expect(
      _rect(tester, 'A1').right,
      lessThanOrEqualTo(_rect(tester, 'A2').left),
    );
    expect(_rect(tester, 'A2').top, closeTo(_rect(tester, 'A1').top, 1));
    // Past it, the cells of a row stack in source order.
    expect(
      _rect(tester, 'A4').top,
      greaterThanOrEqualTo(_rect(tester, 'A3').bottom),
    );
    expect(
      _rect(tester, 'Leaf').top,
      greaterThanOrEqualTo(_rect(tester, 'A4').bottom),
    );
    expect(_rect(tester, 'A4').left, closeTo(_rect(tester, 'A3').left, 1));
  });

  testWidgets('display:table boxes deeper than the budget stack their cells', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _nestedCssTables(4),
        const HtmlRenderConfig(
          selection: HtmlSelectionConfig(enabled: false),
          maxLayoutNesting: 2,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_rect(tester, 'A1').top, closeTo(_rect(tester, 'A0').top, 1));
    expect(
      _rect(tester, 'A1').left,
      greaterThanOrEqualTo(_rect(tester, 'A0').right),
    );
    expect(
      _rect(tester, 'A3').top,
      greaterThanOrEqualTo(_rect(tester, 'A2').bottom),
    );
    expect(
      _rect(tester, 'Leaf').top,
      greaterThanOrEqualTo(_rect(tester, 'A3').bottom),
    );
  });

  testWidgets('flex rows deeper than the budget become block flow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _nestedFlexRows(4),
        const HtmlRenderConfig(
          selection: HtmlSelectionConfig(enabled: false),
          maxLayoutNesting: 2,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_rect(tester, 'A1').top, closeTo(_rect(tester, 'A0').top, 1));
    expect(
      _rect(tester, 'A1').left,
      greaterThanOrEqualTo(_rect(tester, 'A0').right),
    );
    expect(
      _rect(tester, 'A3').top,
      greaterThanOrEqualTo(_rect(tester, 'A2').bottom),
    );
    expect(
      _rect(tester, 'Leaf').top,
      greaterThanOrEqualTo(_rect(tester, 'A3').bottom),
    );
  });

  testWidgets('grids deeper than the budget stack their items', (tester) async {
    var html = 'Leaf';
    for (var i = 3; i >= 0; i--) {
      html =
          '<div style="display:grid;grid-template-columns:1fr 3fr">'
          '<div>A$i</div><div>$html</div></div>';
    }
    await tester.pumpWidget(
      _host(
        html,
        const HtmlRenderConfig(
          selection: HtmlSelectionConfig(enabled: false),
          maxLayoutNesting: 2,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_rect(tester, 'A1').top, closeTo(_rect(tester, 'A0').top, 1));
    expect(
      _rect(tester, 'A1').left,
      greaterThanOrEqualTo(_rect(tester, 'A0').right),
    );
    expect(
      _rect(tester, 'A3').top,
      greaterThanOrEqualTo(_rect(tester, 'A2').bottom),
    );
    expect(
      _rect(tester, 'Leaf').top,
      greaterThanOrEqualTo(_rect(tester, 'A3').bottom),
    );
  });

  testWidgets('mixed containers share one budget', (tester) async {
    // table > display:table > flex > table: the fourth container is past a
    // budget of three, whichever kind it is.
    const html =
        '<table><tr><td>T0</td><td>'
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:30%">C1</div>'
        '<div style="display:table-cell;width:70%">'
        '<div style="display:flex"><div style="flex:1">F2</div>'
        '<div style="flex:1"><table><tr><td>T3</td><td>Leaf</td></tr></table>'
        '</div></div></div></div></td></tr></table>';
    await tester.pumpWidget(
      _host(
        html,
        const HtmlRenderConfig(
          selection: HtmlSelectionConfig(enabled: false),
          maxLayoutNesting: 3,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // The table and the display:table box are laid out as tables; the
    // fourth container (the inner table) is past the budget.
    expect(find.byType(CssTable), findsNWidgets(2));
    expect(_rect(tester, 'F2').top, closeTo(_rect(tester, 'C1').top, 1));
    expect(
      _rect(tester, 'Leaf').top,
      greaterThanOrEqualTo(_rect(tester, 'T3').bottom),
    );
  });

  testWidgets('a hundred nested tables render all content in bounded time', (
    tester,
  ) async {
    final stopwatch = Stopwatch()..start();
    await tester.pumpWidget(
      _host(
        _nestedTables(100),
        const HtmlRenderConfig(selection: HtmlSelectionConfig(enabled: false)),
      ),
    );
    stopwatch.stop();
    expect(tester.takeException(), isNull);
    expect(find.byType(CssTable), findsNWidgets(32));
    expect(find.textContaining('A99', findRichText: true), findsOneWidget);
    expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    expect(stopwatch.elapsed, lessThan(perfBudget(const Duration(seconds: 5))));
  }, tags: [perfTag]);

  // Boxes that ask their content for its dry layout do so with Flutter's
  // caches off in debug builds, and once more at every level.
  for (final (name, depth, levels) in const [
    (
      'gradient text in inline flex boxes',
      11,
      [
        ('<div style="display:inline-flex"><div>a</div><div>', '</div></div>'),
        ('<span style="$_gradientText;display:inline-block">b', '</span>'),
      ],
    ),
    (
      'boxes at the top of their line in tables',
      10,
      [
        ('<table><tr><td>a</td><td>', '</td></tr></table>'),
        (
          '<div style="display:inline-block;width:300px;vertical-align:top">',
          '</div> b',
        ),
      ],
    ),
    (
      'gradient text in tables too wide for the view',
      22,
      [
        ('<div style="max-width:300px">', '</div>'),
        ('<table><tr><td>a', '</td></tr></table>'),
        ('<span style="$_gradientText;display:inline-block">b', '</span>'),
        (
          '<table style="min-width:500px"><tr><td>c</td><td>',
          '</td></tr></table>',
        ),
      ],
    ),
  ]) {
    testWidgets('$name lay out in bounded time', (tester) async {
      var html = 'Leaf https://example.com/${'path' * 20}';
      for (var i = depth - 1; i >= 0; i--) {
        final (open, close) = levels[i % levels.length];
        html = '$open$html$close';
      }
      final stopwatch = Stopwatch()..start();
      await tester.pumpWidget(
        _host(
          html,
          const HtmlRenderConfig(
            selection: HtmlSelectionConfig(enabled: false),
          ),
          width: 320,
        ),
      );
      stopwatch.stop();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
      expect(
        stopwatch.elapsed,
        lessThan(perfBudget(const Duration(seconds: 3))),
      );
    }, tags: [perfTag]);
  }
}
