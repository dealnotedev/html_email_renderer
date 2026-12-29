import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../../analysis/html_render_report.dart';
import '../../config/html_render_config.dart' show HtmlOverflowStrategy;
import '../../widget/html_ink_overflow.dart';
import '../link_detector.dart' show stripInvisibleBreaks;
import 'block_overflow_scroll.dart' show RenderBlockScrollViewport;

/// A render box that knows after layout whether its content is wider than
/// the box ([htmlWideContentOf]).
abstract interface class HtmlWideContentSource implements RenderBox {
  /// What the content is.
  HtmlWideContentKind get wideContentKind;

  /// Where the whole content lies, in the box's coordinates, when the box
  /// is too narrow for it; null when it fits.
  Rect? get wideContentRect;
}

/// Whether [overflow] lays the message out at the view's width without
/// scaling or panning it as a whole, so that single pieces may not fit.
bool htmlLaysOutAtViewWidth(HtmlOverflowStrategy overflow) =>
    switch (overflow) {
      HtmlOverflowStrategy.adaptive ||
      HtmlOverflowStrategy.clip ||
      HtmlOverflowStrategy.scrollableBlocks => true,
      HtmlOverflowStrategy.fitToWidth ||
      HtmlOverflowStrategy.horizontalScroll => false,
    };

/// The content below [root] (a laid-out message or a part of it) that does
/// not fit, for `HtmlRenderReport.wideContent`: what scrolls on its own, and
/// what the view cuts off or breaks. In document order, at most
/// [HtmlRenderReport.maxWideContent] pieces.
List<HtmlWideContent> htmlWideContentOf(RenderObject root) {
  final found = <HtmlWideContent>[];
  void visit(RenderObject node, RenderBox? view) {
    if (found.length >= HtmlRenderReport.maxWideContent) return;
    if (node is HtmlWideContentSource && node.hasSize) {
      final rect = node.wideContentRect;
      if (rect != null &&
          (node is RenderBlockScrollViewport ||
              view != null && _isCut(node, rect, view))) {
        found.add(
          HtmlWideContent(
            kind: node.wideContentKind,
            naturalWidth: rect.width,
            availableWidth: node.size.width,
          ),
        );
      }
    } else if (node is RenderHtmlInkOverflowScope ||
        node is RenderHtmlInkOverflowClip) {
      view = node as RenderBox;
    } else if (node is RenderClipRect || node is RenderClipRRect) {
      // The author cuts off what is too wide here.
      view = null;
    }
    node.visitChildren((child) => visit(child, view));
  }

  visit(root, null);
  return List.unmodifiable(found);
}

/// The [HtmlWideContentSource.wideContentRect] of [box], a row of flex items
/// or a grid: the box together with the children that show something past its
/// left or right edge.
Rect? htmlWideChildrenRect(RenderBox box) {
  final own = Offset.zero & box.size;
  var whole = own;
  box.visitChildren((child) {
    if (child is! RenderBox || !child.hasSize) return;
    final rect = (child.parentData! as BoxParentData).offset & child.size;
    if ((rect.left < -0.5 || rect.right > own.right + 0.5) &&
        _showsSomething(child)) {
      whole = Rect.fromLTRB(
        math.min(whole.left, rect.left),
        own.top,
        math.max(whole.right, rect.right),
        own.bottom,
      );
    }
  });
  return whole == own ? null : whole;
}

/// Whether [view] cuts off part of [rect], the content of [box], and there
/// is something to see in it.
bool _isCut(RenderBox box, Rect rect, RenderBox view) {
  final shown = MatrixUtils.transformRect(box.getTransformTo(view), rect);
  return (shown.right > view.size.width + 0.5 || shown.left < -0.5) &&
      _showsSomething(box);
}

bool _showsSomething(RenderObject node) {
  if (node is RenderImage) return true;
  if (node is RenderParagraph &&
      stripInvisibleBreaks(
        node.text.toPlainText(includePlaceholders: false),
      ).trim().isNotEmpty) {
    return true;
  }
  var shows = false;
  node.visitChildren((child) => shows = shows || _showsSomething(child));
  return shows;
}
