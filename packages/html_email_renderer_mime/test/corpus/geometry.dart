import 'dart:math' as math;

import 'package:flutter/rendering.dart';

final _word = RegExp(r'[^\s\ufffc]+');
// Zero-width controls and the renderer's selection filler keep offsets
// stable. They do not constitute words on their own.
final _hasText = RegExp(
  r'[^\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufdd0]',
);

typedef _Fragment = ({Rect rect, RenderParagraph owner});

// Nearby lines can share part of the font's ascent/descent. Require
// substantial vertical overlap and more than edge rounding in width.
bool _obscures(_Fragment a, _Fragment b) {
  if (a.owner == b.owner || !a.rect.overlaps(b.rect)) return false;
  final common = a.rect.intersect(b.rect);
  return common.width > 2 &&
      common.height > math.min(a.rect.height, b.rect.height) * .4;
}

/// Measures laid-out message text at the initial scroll position.
///
/// All coordinates are logical pixels in the host view. Gaps are distances
/// without text, including leading space and areas occupied by images.
/// Counts are diagnostic: [viewport] overflow can be horizontally scrollable,
/// and an ellipsis can be intentional. Each fragment touching text from an
/// earlier paragraph in the vertical sweep contributes at most one overlap.
Map<String, int> inspectGeometry(
  Rect viewport,
  Iterable<RenderParagraph> paragraphs,
) {
  var words = 0;
  var clipped = 0;
  var tiny = 0;
  final fragments = <_Fragment>[];
  final screen = Rect.fromLTRB(
    viewport.left,
    viewport.top,
    viewport.right,
    double.infinity,
  );
  final clips = <RenderObject, Rect?>{};

  // The enclosing vertical scroller can reveal text below the fold.
  // Cache shared clip paths, especially the fitted document's ink clip.
  Rect? clipFor(RenderObject node) {
    if (clips.containsKey(node)) return clips[node];
    if (node is RenderOpacity && node.opacity == 0 ||
        node is RenderOffstage && node.offstage) {
      return null;
    }
    final parent = node.parent;
    if (parent == null ||
        parent is RenderAbstractViewport &&
            node is RenderBox &&
            !node.constraints.hasBoundedHeight) {
      return screen;
    }
    final inherited = clipFor(parent);
    if (inherited == null) return clips[node] = null;
    final local = parent.describeApproximatePaintClip(node);
    // Responsive alternatives and screen-reader descriptions often sit
    // in a 1 × 1 overflow:hidden box. Check the authored box before any
    // intersection or scaling: a squeezed column can also have 1 px left.
    if (local != null && local.width <= 1 && local.height <= 1) {
      return clips[node] = null;
    }
    return clips[node] = local == null
        ? inherited
        : inherited.intersect(
            MatrixUtils.transformRect(parent.getTransformTo(null), local),
          );
  }

  for (final paragraph in paragraphs) {
    final inherited = clipFor(paragraph);
    if (inherited == null) continue;
    final transform = paragraph.getTransformTo(null);
    final truncated = paragraph.didExceedMaxLines;
    final ownClip =
        paragraph.overflow != TextOverflow.visible &&
        (truncated ||
            paragraph.textSize.width > paragraph.size.width ||
            paragraph.textSize.height > paragraph.size.height);
    final clip = ownClip
        ? inherited.intersect(
            MatrixUtils.transformRect(transform, Offset.zero & paragraph.size),
          )
        : inherited;
    final tolerantClip = clip.inflate(1);
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final wordsBefore = words;
    final clippedBefore = clipped;
    for (final word in _word.allMatches(text)) {
      if (!_hasText.hasMatch(word[0]!)) continue;
      var cut = false;
      var height = 0.0;
      final selection = TextSelection(
        baseOffset: word.start,
        extentOffset: word.end,
      );
      for (final box in paragraph.getBoxesForSelection(selection)) {
        final rect = MatrixUtils.transformRect(transform, box.toRect());
        if (rect.isEmpty || !rect.isFinite) continue;
        height = math.max(height, rect.height);
        if (tolerantClip.intersect(rect) != rect) cut = true;
        final visible = rect.intersect(clip);
        if (!visible.isEmpty) fragments.add((rect: visible, owner: paragraph));
      }
      if (height == 0 && !truncated) continue;
      words++;
      if (cut || height == 0) clipped++;
      if (height > 0 && height < 9) tiny++;
    }
    // An ellipsis can replace only the tail of the last word, leaving
    // a nonempty selection entirely inside the paragraph.
    if (truncated && words > wordsBefore && clipped == clippedBefore) clipped++;
  }
  fragments.sort((a, b) => a.rect.top.compareTo(b.rect.top));
  final active = <_Fragment>[];
  var overlaps = 0;
  var bottom = viewport.top;
  var largestGap = 0.0;
  for (final fragment in fragments) {
    final rect = fragment.rect;
    active.removeWhere((other) => other.rect.bottom <= rect.top);
    if (active.any((other) => _obscures(fragment, other))) overlaps++;
    active.add(fragment);
    largestGap = math.max(largestGap, rect.top - bottom);
    bottom = math.max(bottom, rect.bottom);
  }
  return {
    'words': words,
    'clipped': clipped,
    'tiny': tiny,
    'overlaps': overlaps,
    'largestGap': largestGap.round(),
  };
}
