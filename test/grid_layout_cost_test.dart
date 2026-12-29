// Layout cost of nested grid containers.
//
// A grid measures each item at its column's width and then stretches it to
// its row. If the second layout reached the nested content again, nested
// grids would cost 2^depth layouts, and a message under 3 KB could freeze
// the reader. These tests count real layouts (debugProfileLayoutsEnabled)
// and grid layout passes (RenderCssGridBox.debugLayoutCount, dry ones
// included) of grids nested in grids and in every other container, and
// require them to grow linearly with depth.

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/layout/css_grid_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

typedef _Shape = String Function(int level, String inner);

const _grid = 'display:grid;grid-template-columns:1fr 1fr';

final _shapes = <String, _Shape>{
  'grids': (i, inner) =>
      '<div style="$_grid"><div>$inner</div><div>A$i</div></div>',
  'grids as grid items': (i, inner) =>
      '<div style="$_grid">$inner<div>A$i</div></div>',
  'grids beside a taller item': (i, inner) =>
      '<div style="$_grid"><div style="padding:1px">$inner</div>'
      '<div>A$i${'<br>more' * (i + 2)}</div></div>',
  'grids of auto columns': (i, inner) =>
      '<div style="display:grid;grid-template-columns:auto auto">'
      '<div>$inner</div><div>A$i</div></div>',
  'grids of fixed and flexible columns': (i, inner) =>
      '<div style="display:grid;grid-template-columns:20px 1fr;gap:2px">'
      '<div>A$i</div><div>$inner</div></div>',
  'grids with percentage heights': (i, inner) =>
      '<div style="$_grid"><div style="height:100%">'
      '<div style="height:100%">$inner</div></div><div>A$i<br>b</div></div>',
  'grids in flex items': (i, inner) =>
      '<div style="display:flex"><div style="flex:1;$_grid"><div>$inner</div>'
      '<div>A$i</div></div><div>B$i<br>more</div></div>',
  'flex containers in grid items': (i, inner) =>
      '<div style="$_grid"><div style="display:flex"><div>$inner</div>'
      '<div>A$i</div></div><div>B$i<br>more<br>more</div></div>',
  'flex columns in grid items': (i, inner) =>
      '<div style="$_grid"><div style="display:flex;flex-direction:column">'
      '<div style="flex:1">$inner</div><div>A$i</div></div>'
      '<div>B$i<br>b<br>c</div></div>',
  'tables in grid items': (i, inner) =>
      '<div style="$_grid"><div><table height="100%"><tr><td>$inner</td>'
      '<td>A$i</td></tr></table></div><div>B$i<br>more</div></div>',
  'grids in baseline table cells': (i, inner) =>
      '<table><tr><td valign="baseline"><div style="$_grid"><div>$inner</div>'
      '<div>A$i</div></div></td><td valign="baseline">B$i</td></tr></table>',
  'inline-blocks in grid items': (i, inner) =>
      '<div style="display:grid;grid-template-columns:auto auto">'
      '<div>A$i <span style="display:inline-block">$inner</span></div>'
      '<div>B$i</div></div>',
  'floats in grid items': (i, inner) =>
      '<div style="$_grid"><div><div style="float:left">$inner</div>A$i</div>'
      '<div>B$i</div></div>',
  'lists in grid items': (i, inner) =>
      '<div style="$_grid"><ul><li>$inner</li></ul><div>A$i</div></div>',
};

String _nested(int depth, _Shape wrap) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html = wrap(i, html);
  }
  return html;
}

Widget _host(String html, {int? maxLayoutNesting}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: 600,
        child: HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(
            selection: const HtmlSelectionConfig(enabled: false),
            maxLayoutNesting: maxLayoutNesting ?? 64,
          ),
        ),
      ),
    ),
  ),
);

/// Pumps [html] and returns how many render objects and paragraphs were
/// laid out during that frame, and how many grid layout passes ran.
Future<Map<String, int>> _countLayouts(WidgetTester tester, String html) async {
  await tester.pumpWidget(const SizedBox());
  debugProfileLayoutsEnabled = true;
  FlutterTimeline.debugCollectionEnabled = true;
  FlutterTimeline.debugReset();
  RenderCssGridBox.debugLayoutCount = 0;
  try {
    await tester.pumpWidget(_host(html));
    final timings = FlutterTimeline.debugCollect();
    return {
      'layouts': timings.aggregatedBlocks.fold(
        0,
        (sum, block) => sum + block.count,
      ),
      'paragraphs': timings.getAggregated('RenderParagraph').count,
      'passes': RenderCssGridBox.debugLayoutCount,
    };
  } finally {
    debugProfileLayoutsEnabled = false;
    FlutterTimeline.debugCollectionEnabled = false;
    FlutterTimeline.debugReset();
  }
}

void main() {
  for (final MapEntry(key: name, value: shape) in _shapes.entries) {
    testWidgets('nested $name lay out in linear time', (tester) async {
      final counts = <int, Map<String, int>>{};
      for (final depth in const [3, 6, 12]) {
        counts[depth] = await _countLayouts(tester, _nested(depth, shape));
        expect(tester.takeException(), isNull);
      }
      for (final type in const ['layouts', 'paragraphs', 'passes']) {
        final c3 = counts[3]![type]!;
        final c6 = counts[6]![type]!;
        final c12 = counts[12]![type]!;
        // Twice the depth costs about twice the layouts (linear growth,
        // plus a constant for the frame). Doubling per level would make
        // depth 12 cost 64 times depth 6.
        expect(
          c12,
          lessThanOrEqualTo(2.5 * c6 + 8),
          reason: '$type at depth 3/6/12: $c3/$c6/$c12',
        );
      }
      expect(counts[12]!['passes'], greaterThanOrEqualTo(12));
    });
  }

  testWidgets('grids nested up to the default limit render quickly', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: shape) in _shapes.entries) {
      await tester.pumpWidget(const SizedBox());
      final html = _nested(32, shape);
      final stopwatch = Stopwatch()..start();
      await tester.pumpWidget(_host(html, maxLayoutNesting: 32));
      stopwatch.stop();
      expect(tester.takeException(), isNull, reason: name);
      expect(
        stopwatch.elapsed,
        lessThan(perfBudget(const Duration(seconds: 5))),
        reason: '$name took ${stopwatch.elapsed}',
      );
      expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    }
  }, tags: [perfTag]);

  testWidgets('a change deep inside nested grids lays out in linear time', (
    tester,
  ) async {
    Future<int> relayout(int depth) async {
      await tester.pumpWidget(const SizedBox());
      final leaf = ValueNotifier('Leaf');
      addTearDown(leaf.dispose);
      Widget grid = ValueListenableBuilder(
        valueListenable: leaf,
        builder: (context, text, _) => Text(text),
      );
      for (var i = 0; i < depth; i++) {
        grid = CssGridBox(
          tracks: const [CssGridTrack.flex(1), CssGridTrack.auto()],
          children: [grid, Text('A$i\nmore')],
        );
      }
      await tester.pumpWidget(
        MaterialApp(home: SingleChildScrollView(child: grid)),
      );
      final before = tester.getSize(find.byType(CssGridBox).first).height;
      RenderCssGridBox.debugLayoutCount = 0;
      leaf.value = 'Leaf\ntwo\nthree';
      await tester.pump();
      expect(
        tester.getSize(find.byType(CssGridBox).first).height,
        greaterThan(before),
        reason: 'the rows grow with their item',
      );
      return RenderCssGridBox.debugLayoutCount;
    }

    final c6 = await relayout(6);
    final c12 = await relayout(12);
    expect(c12, lessThanOrEqualTo(2.5 * c6 + 8), reason: '$c6/$c12');
  });

  testWidgets('a repeat() inside another is no track list', (tester) async {
    // Chrome drops both declarations and stacks the items. Four levels
    // would be a hundred million tracks.
    for (final tracks in [
      'repeat(2,repeat(2,1fr))',
      'repeat(100,repeat(100,repeat(100,repeat(100,1fr))))',
    ]) {
      await tester.pumpWidget(
        _host(
          '<div style="display:grid;grid-template-columns:$tracks">'
          '<div>Alpha</div><div>Bravo</div></div>',
        ),
      );
      expect(tester.takeException(), isNull, reason: tracks);
      expect(
        tester.getTopLeft(find.textContaining('Bravo', findRichText: true)).dx,
        0,
        reason: tracks,
      );
    }
  });
}
