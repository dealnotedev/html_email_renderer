import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

String _pair(String id) =>
    '<table><tr><td>${id}Left</td><td>${id}Right</td></tr></table>';

void _expectRow(WidgetTester tester, String id) {
  final left = textRect(tester, '${id}Left');
  final right = textRect(tester, '${id}Right');
  expect(right.top, closeTo(left.top, 0.01));
  expect(right.left, greaterThanOrEqualTo(left.right));
}

void _expectStack(WidgetTester tester, String id) {
  expect(
    textRect(tester, '${id}Right').top,
    greaterThanOrEqualTo(textRect(tester, '${id}Left').bottom),
  );
}

void main() {
  testWidgets('table grids share one budget and keep excess cells readable', (
    tester,
  ) async {
    final html = _pair('First') + _pair('Next');
    const config = HtmlRenderConfig(maxTableGridSlots: 3);
    await pumpHtmlEmail(tester, html, config: config);
    _expectRow(tester, 'First');
    _expectStack(tester, 'Next');

    await pumpHtmlEmail(
      tester,
      html,
      config: config.copyWith(maxTableGridSlots: 4),
    );
    _expectRow(tester, 'First');
    _expectRow(tester, 'Next');
  });

  testWidgets('sparse tables reserve the empty slots in their rectangle', (
    tester,
  ) async {
    final html =
        '<table style="border-collapse:collapse">'
        '<tr><td>TopLeft</td><td>TopRight</td></tr>'
        '<tr><td>Only cell</td></tr></table>'
        '${_pair('Next')}';
    await pumpHtmlEmail(
      tester,
      html,
      config: const HtmlRenderConfig(maxTableGridSlots: 5),
    );
    _expectRow(tester, 'Top');
    _expectStack(tester, 'Next');

    // The first grid no longer fits. A later small table can still fit.
    await pumpHtmlEmail(
      tester,
      html,
      config: const HtmlRenderConfig(maxTableGridSlots: 3),
    );
    _expectStack(tester, 'Top');
    _expectRow(tester, 'Next');
  });

  testWidgets('sibling runs of anonymous cells count as separate grids', (
    tester,
  ) async {
    String cells(String id) =>
        '<span style="display:table-cell">${id}Left</span>'
        '<span style="display:table-cell">${id}Right</span>';
    await pumpHtmlEmail(
      tester,
      '<div>${cells('First')}<p>Body</p>${cells('Next')}</div>',
      config: const HtmlRenderConfig(maxTableGridSlots: 2),
    );
    _expectRow(tester, 'First');
    _expectStack(tester, 'Next');
  });

  testWidgets('overlapping spans consume their full area', (tester) async {
    // The 2x2 rectangle costs five slots because the two spans overlap.
    await pumpHtmlEmail(
      tester,
      '<table><tr><td>One</td><td rowspan="2">Two</td></tr>'
      '<tr><td colspan="2">Three</td></tr></table>${_pair('Next')}',
      config: const HtmlRenderConfig(maxTableGridSlots: 6),
    );
    _expectStack(tester, 'Next');
  });

  testWidgets('a zero allowance stacks cells and keeps the caption', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<table><caption>Summary</caption><tr><td>FirstLeft</td>'
      '<td>FirstRight</td></tr></table>',
      config: const HtmlRenderConfig(maxTableGridSlots: 0),
    );
    _expectStack(tester, 'First');
    expect(
      textRect(tester, 'Summary').bottom,
      lessThanOrEqualTo(textRect(tester, 'FirstLeft').top),
    );
  });

  testWidgets('a revisited sliver table keeps its original grid allowance', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final html = _pair('First') + '<p>Body</p>' * 200 + _pair('Last');
    await tester.pumpWidget(
      htmlEmailTestHost(
        CustomScrollView(
          controller: scroll,
          slivers: [
            SliverHtmlEmail(
              html: html,
              config: const HtmlRenderConfig(
                maxTableGridSlots: 2,
                memoryBudget: HtmlMemoryBudget(maxCachedChunks: 2),
              ),
            ),
          ],
        ),
        scrollable: false,
      ),
    );
    _expectRow(tester, 'First');
    await tester.scrollUntilVisible(
      find.text('LastRight', findRichText: true),
      400,
    );
    await tester.pumpAndSettle();
    _expectStack(tester, 'Last');
    expect(find.text('FirstLeft', findRichText: true), findsNothing);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    _expectRow(tester, 'First');
  });
}
