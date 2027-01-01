import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/layout/block_overflow_scroll.dart';
import 'package:material_ui/material_ui.dart';

import 'support/hosts.dart';
import 'support/perf.dart';
import 'support/perf_budget.dart';
import 'support/test_fonts.dart';

// Blocks that scroll on their own (HtmlOverflowStrategy.scrollableBlocks):
// what screen readers find in them, and what a rotation or another message
// leaves of them.

const _config = HtmlRenderConfig(
  defaultFontFamily: htmlTestSans,
  overflow: HtmlOverflowStrategy.scrollableBlocks,
);

/// The words of the message, `(word, rect in the view, lines it takes)`.
List<(String, Rect, int)> _words(WidgetTester tester) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  final words = <(String, Rect, int)>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    for (final match in RegExp(r'[^\s\u00a0\ufffc\u200b]+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: match.start, extentOffset: match.end),
      );
      if (boxes.isEmpty) continue;
      final rect = boxes
          .map((box) => box.toRect())
          .reduce((a, b) => a.expandToInclude(b));
      words.add((
        match[0]!,
        MatrixUtils.transformRect(
          paragraph.getTransformTo(null),
          rect,
        ).shift(-view),
        {for (final box in boxes) box.top.round()}.length,
      ));
    }
  }
  return words;
}

/// The block scrollers of the message that scroll, outermost first.
List<RenderBlockScrollViewport> _scrollers(WidgetTester tester) => tester
    .renderObjectList<RenderBlockScrollViewport>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(HtmlBlockScroller),
      ),
    )
    .where((scroller) => scroller.overflows)
    .toList();

ScrollPosition _position(RenderBlockScrollViewport scroller) =>
    scroller.offset as ScrollPosition;

void main() {
  testWidgets('another text scale keeps the semantics tree consistent', (
    tester,
  ) async {
    // The line in the cell scrolls at the larger text scale only.
    const html =
        '<table><tr><td><p style="white-space:nowrap">unbreakablelongwordhere '
        '\u2022 Total</p></td><td>some other words here</td></tr></table>';
    final semantics = tester.ensureSemantics();
    for (final scale in [1.3, 1.6, 1.3]) {
      await pumpHtmlEmail(
        tester,
        html,
        width: 375,
        textScale: scale,
        config: _config,
      );
      expect(tester.takeException(), isNull, reason: '$scale');
      expect(_scrollers(tester), hasLength(scale > 1.5 ? 1 : 0));
    }
    semantics.dispose();
  });

  testWidgets('a wide block keeps a semantics node for each paragraph', (
    tester,
  ) async {
    List<String> nodes() {
      final labels = <String>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.label.isNotEmpty) {
          labels.add(
            '${data.label}${data.flagsCollection.isHeader ? ' (header)' : ''}',
          );
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.renderViews.first.debugSemantics!);
      return labels;
    }

    const html =
        '<div style="width:600px"><h2>Password reset</h2><p>We received a '
        'request.</p><p>Kind regards</p></div>';
    const separate = [
      'Password reset (header)',
      'We received a request.',
      'Kind regards',
    ];
    for (final width in [320.0, 700.0, 320.0]) {
      await pumpHtmlEmail(tester, html, width: width, config: _config);
      expect(_scrollers(tester), hasLength(width < 600 ? 1 : 0));
      expect(nodes(), separate, reason: '$width');
    }
  });

  for (final (name, columns) in const [('fits', 2), ('is wide', 9)]) {
    testWidgets('a long table that $name offers screen readers the rows on '
        'screen', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      String rows(int from, int to) =>
          '<table cellpadding="6">${[for (var row = from; row < to; row++) '<tr>${'<td>Row $row</td>' * columns}</tr>'].join()}</table>';
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailScrollView(
            // The first table is kept alive off screen.
            html: rows(0, 10) + rows(10, 200),
            keepAlive: HtmlSliverKeepAlive.visited,
            scrollController: controller,
            config: _config,
          ),
        ),
      );
      for (var offset = 0.0; offset < 1600; offset += 90) {
        controller.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$offset');
        // The rows in the tree, and those that are not hidden.
        final inTree = <int>{};
        final shown = <int>{};
        void visit(SemanticsNode node) {
          if (RegExp(r'^Row (\d+)$').firstMatch(node.label) case final match?) {
            final row = int.parse(match[1]!);
            inTree.add(row);
            if (!node.flagsCollection.isHidden) shown.add(row);
          }
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }

        visit(tester.binding.renderViews.first.debugSemantics!);
        final onScreen = {
          for (final paragraph in tester.renderObjectList<RenderParagraph>(
            find.byType(RichText),
          ))
            if (MatrixUtils.transformRect(
                  paragraph.getTransformTo(null),
                  Offset.zero & paragraph.size,
                )
                case final rect when rect.bottom > 0 && rect.top < 800)
              int.parse(paragraph.text.toPlainText().split(' ')[1]),
        };
        expect(shown, onScreen, reason: '$offset');
        expect(inTree.length, lessThan(60), reason: '$offset');
      }
      semantics.dispose();
    });
  }

  testWidgets('wide blocks kept alive off screen leave the semantics tree', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailScrollView(
          html:
              '<p>${'word ' * 40}</p><table><tr>${'<td>Column</td>' * 14}</tr></table>' *
              40,
          keepAlive: HtmlSliverKeepAlive.visited,
          scrollController: controller,
          config: _config,
        ),
      ),
    );
    for (final by in const [-300.0, -300.0, 300.0]) {
      await tester.fling(find.byType(HtmlEmailScrollView), Offset(0, by), 3000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(controller.offset, greaterThan(500));
    semantics.dispose();
  });

  testWidgets('a label outside its fixed-width box keeps its semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpHtmlEmail(
      tester,
      '<div style="padding:20px"><div style="position:relative;width:30px;'
      'height:20px"><div style="position:absolute;top:20px;left:0;'
      'white-space:nowrap">Long tooltip</div></div></div>',
      config: _config,
    );
    await tester.pump();
    expect(
      tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label),
      contains('Long tooltip'),
    );
    semantics.dispose();
  });

  testWidgets('many wide blocks take linear time', (tester) async {
    Future<HtmlPerfSample> sample(int count) =>
        measure('wide blocks', 'layout', count, () async {
          final stopwatch = Stopwatch()..start();
          await tester.pumpWidget(
            htmlEmailTestHost(
              HtmlEmailView(
                key: UniqueKey(),
                html: '<pre>${'code ' * 14}</pre>' * count,
                config: _config,
              ),
            ),
          );
          return stopwatch.elapsed;
        }, runs: 3);

    final small = await sample(500);
    final large = await sample(2000);
    expectScalesLinearly(small, large, sizeRatio: 4, slack: 2);
  }, tags: [perfTag]);

  testWidgets('a block scrolled to its end that fits after a rotation starts '
      'at its start edge', (tester) async {
    final handle = tester.ensureSemantics();
    final html =
        '<div style="white-space:nowrap">'
        '${List.generate(12, (i) => 'word$i').join(' ')}</div>';
    await pumpHtmlEmail(tester, html, width: 360, config: _config);
    final position = _position(_scrollers(tester).single)
      ..jumpTo(_position(_scrollers(tester).single).maxScrollExtent);
    await tester.pump();
    await pumpHtmlEmail(tester, html, width: 780, config: _config);
    expect(tester.takeException(), isNull);
    expect(_scrollers(tester), isEmpty);
    expect(position.pixels, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    handle.dispose();
  });

  testWidgets('another message starts at its start edge', (tester) async {
    String table(String cell) =>
        '<table><tr>${'<td>$cell</td>' * 12}</tr></table>';
    Future<ScrollPosition> show(
      String html, {
      HtmlRenderConfig config = _config,
    }) async {
      await pumpHtmlEmail(tester, html, width: 360, config: config);
      await tester.pumpAndSettle();
      return _position(_scrollers(tester).single);
    }

    (await show(table('1234567890'))).jumpTo(150);
    // The same message keeps its place.
    final kept = await show(
      table('1234567890'),
      config: _config.copyWith(baseFontSize: 15),
    );
    expect(kept.pixels, 150);
    expect((await show(table('9876543210'))).pixels, 0);
    expect(tester.takeException(), isNull);
  });

  for (final overflow in HtmlOverflowStrategy.values) {
    testWidgets('the layout does not depend on the width shown before '
        '(${overflow.name})', (tester) async {
      final config = _config.copyWith(overflow: overflow);
      const word = 'https://example.com/a/long/path?q=query';
      for (final html in const [
        '<div style="width:150px"><table><tr><td>Link</td><td>$word</td></tr>'
            '</table></div>',
        '<blockquote dir="rtl" style="float:right;width:120px">'
            '<span style="white-space:nowrap">$word</span></blockquote>',
        '<div style="display:flex"><div style="padding:5%">unbreakablelong'
            'wordhere</div><div style="flex:0 0 200px">x</div></div>',
      ]) {
        Future<List<String>> after(List<(double, double)> steps) async {
          await tester.pumpWidget(const SizedBox());
          for (final (width, scale) in steps) {
            await pumpHtmlEmail(
              tester,
              html,
              width: width,
              textScale: scale,
              config: config,
            );
            expect(tester.takeException(), isNull, reason: '$width $scale');
          }
          return [for (final (word, rect, _) in _words(tester)) '$word $rect'];
        }

        expect(
          await after([(700, 1), (375, 1.7), (375, 1)]),
          await after([(375, 1)]),
          reason: html,
        );
      }
    });
  }
}
