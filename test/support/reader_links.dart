import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// A selection can include spaces past the wrap edge and empty space at
// its centre. Check each word inside the actual clips along its paint
// path. A word can be on screen and still hidden by its parent.
List<Rect> visibleWordRects(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final start = plain.indexOf(text);
    if (start < 0) continue;
    final transform = paragraph.getTransformTo(null);
    Rect? clip;
    for (
      RenderObject node = paragraph;
      node.parent != null;
      node = node.parent!
    ) {
      final parent = node.parent!;
      final local = parent.describeApproximatePaintClip(node);
      if (local == null) continue;
      final global = MatrixUtils.transformRect(
        parent.getTransformTo(null),
        local,
      );
      clip = clip?.intersect(global) ?? global;
    }
    final fragments = <Rect>[];
    for (final word in RegExp(r'\S+').allMatches(text)) {
      final before = fragments.length;
      for (final box in paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: start + word.start,
          extentOffset: start + word.end,
        ),
      )) {
        if (box.toRect().isEmpty) continue;
        final rect = MatrixUtils.transformRect(transform, box.toRect());
        if (clip != null) {
          expect(
            clip.inflate(.5).intersect(rect),
            rect,
            reason: 'Clipped "$text" in $clip',
          );
        }
        fragments.add(rect);
      }
      expect(
        fragments.length,
        greaterThan(before),
        reason: 'Missing word in "$text"',
      );
    }
    return fragments;
  }
  throw TestFailure('No rendered paragraph contains "$text"');
}

/// A second line of a link must dispatch the same URL as its first.
Future<void> checkLinkFragments(
  WidgetTester tester,
  List<Rect> fragments,
  List<String> taps,
  String url, {
  Duration frame = const Duration(milliseconds: 100),
}) async {
  expect(fragments, isNotEmpty);
  for (final fragment in fragments) {
    final previous = taps.length;
    await tester.tapAt(fragment.center);
    await tester.pumpAndSettle(frame);
    expect(taps.skip(previous), [url], reason: 'Tap at ${fragment.center}');
  }
}
