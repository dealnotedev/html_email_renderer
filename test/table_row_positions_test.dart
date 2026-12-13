import 'package:flutter/rendering.dart' show RenderParagraph, debugPrint;
import 'package:flutter_test/flutter_test.dart';

import 'support/hosts.dart';
import 'support/perf.dart';
import 'support/perf_budget.dart';

String _table(int spacers) =>
    '<table cellpadding="0" cellspacing="3" width="100%"'
    ' style="border:2px solid navy;table-layout:fixed;'
    'font-size:16px;line-height:20px">'
    '<tr><td>Header</td></tr>'
    '${'<tr style="height:2px"></tr>' * spacers}'
    '<tr><td>Total</td></tr></table>';

void main() {
  testWidgets('a bordered table keeps the spacing around every empty row', (
    tester,
  ) async {
    final table = await pumpHtmlEmail(tester, _table(40), width: 375);
    final header = tester.getRect(find.text('Header', findRichText: true));
    final total = tester.getRect(find.text('Total', findRichText: true));
    // 2px of border, 3px of spacing, 20px of text, 3px of spacing,
    // then forty 2px rows with 3px after each. The last line ends 5px
    // before the bottom of the table.
    expect(header.top, closeTo(5, .01));
    expect(total.top, closeTo(228, .01));
    expect(total.bottom, closeTo(248, .01));
    expect(table.size.height, closeTo(253, .01));
  });

  testWidgets('relayout scales with row count in a sparse table', (
    tester,
  ) async {
    Future<HtmlPerfSample> sample(int count) async {
      final table = await pumpHtmlEmail(tester, _table(count), width: 375);
      await tester.pumpAndSettle();
      expect(table.size.height, closeTo(53 + 5.0 * count, .01));
      final header = tester.renderObject<RenderParagraph>(
        find.text('Header', findRichText: true),
      );
      // Invalidate the first cell as a font change would. A real frame
      // with two text cells keeps paint work independent of row count.
      return measure(
        'sparse-table',
        'relayout',
        count,
        () async {
          header.markNeedsLayout();
          final watch = Stopwatch()..start();
          await tester.pump();
          return watch.elapsed;
        },
        width: 375,
        warmUp: 3,
        runs: 7,
      );
    }

    final small = await sample(2000);
    final large = await sample(10000);
    debugPrint('Sparse table relayout: ${small.median} → ${large.median}');
    expectScalesLinearly(small, large, sizeRatio: 5);
  }, tags: perfTag);
}
