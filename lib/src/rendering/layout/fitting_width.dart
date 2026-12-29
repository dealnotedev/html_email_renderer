import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'dry_baseline.dart';
import 'paragraph_min_width.dart';

/// A render box that knows itself how narrow it can be laid out without
/// cutting its content ([htmlFittingWidth]).
abstract interface class HtmlFittingWidth {
  /// See [htmlFittingWidth].
  double fittingWidth(double available);
}

/// The width [box] needs to show its content whole when it is offered
/// [available] px (`HtmlOverflowStrategy.adaptive`).
///
/// It is [box]'s min-content width, less what the content can do without:
/// long tokens such as URLs break, a block scroller inside it that has to
/// scroll anyway keeps a readable part of its width, and a table narrows its
/// columns down to their words. A box that still needs more than [available]
/// has to scroll.
///
/// Walks the render tree below [box] down to the nearest block scrollers, so
/// it is only worth calling when the min-content width does not fit.
double htmlFittingWidth(RenderBox box, double available) => cssDryMemo(
  box,
  #fittingWidth,
  available,
  () => _fittingWidth(box, available),
);

double _fittingWidth(RenderBox box, double available) {
  // Asking every box on the way for its own width also makes a change in
  // its content lay out the box that asked again.
  final own = box.getMinIntrinsicWidth(double.infinity);
  if (box is HtmlFittingWidth) {
    return (box as HtmlFittingWidth).fittingWidth(available);
  }
  if (box is RenderParagraph) {
    return htmlParagraphFittingWidth(box, own, available);
  }
  // A `table-layout:fixed` table reports no minimum for its words.
  if (own <= 0 && box is! RenderObjectWithChildMixin<RenderBox>) return own;
  var widest = 0.0;
  box.visitChildren((child) {
    if (child is! RenderBox) return;
    widest = math.max(widest, child.getMinIntrinsicWidth(double.infinity));
  });
  final constrained = box is RenderConstrainedBox;
  // What the box adds around its widest child (padding, borders).
  final extra = constrained ? 0.0 : math.max(0.0, own - widest);
  var needed = 0.0;
  box.visitChildren((child) {
    if (child is! RenderBox) return;
    needed = math.max(needed, htmlFittingWidth(child, available - extra));
  });
  if (constrained) {
    // A width or `min-width` that does not fit gives way: layout clamps it
    // to the space there is.
    final sized = box.additionalConstraints.constrainWidth(needed);
    return sized <= available ? sized : math.min(needed, sized);
  }
  return own < widest ? math.min(own, needed) : needed + extra;
}

/// A box that knows the min-content width CSS gives it. An image reports none
/// to its container, so that one wider than the view shrinks as with
/// `max-width:100%`, and neither does a table for the images in it.
abstract interface class CssMinContentBox {
  /// The box's min-content width, with fixed-width images at their width.
  double get minContentWidth;
}

/// The width the widest fixed-width image in [box] needs, with the padding
/// around it and the columns beside it.
double cssImageWidthIn(RenderBox box) {
  if (box is CssMinContentBox) return (box as CssMinContentBox).minContentWidth;
  var widest = 0.0;
  box.visitChildren((child) {
    if (child is RenderBox) widest = math.max(widest, cssImageWidthIn(child));
  });
  return box is RenderPadding && widest > 0
      ? widest + box.padding.resolve(box.textDirection).horizontal
      : widest;
}
