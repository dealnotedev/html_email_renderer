import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../link_gestures.dart' show HtmlLinkBox;
import 'fitting_width.dart';

/// An inline box of a paragraph (the child of a [WidgetSpan]) whose content
/// applies the system text scale itself: an inline-block, a superscript, a
/// `white-space:nowrap` run, an inline table, a spacer in CSS pixels.
///
/// Flutter draws the child of every [WidgetSpan] enlarged by the text scale
/// of the text around it, as a picture that grows with its line. The text
/// inside such a box reads the text scale once more, so it would grow
/// twice. This box takes the picture scale back: its [child] is laid out in
/// the paragraph's own pixels and drawn at its own size, and its text is
/// scaled once, at its own font size (which matters for a nonlinear
/// [TextScaler]). CSS lengths inside it (padding, borders, widths) keep
/// their size, as they do in blocks.
///
/// Inline images are not wrapped in it: they grow with their line
/// ([InlineImageTextScale]).
class SelfScaledInlineBox extends SingleChildRenderObjectWidget {
  /// Lays out [child] at its own size.
  const SelfScaledInlineBox({super.key, required super.child});

  /// [box], the child of a [WidgetSpan], wrapped by [wrap] in the pixels it
  /// is laid out in: inside a [SelfScaledInlineBox].
  static Widget wrapped(Widget box, Widget Function(Widget box) wrap) =>
      box is SelfScaledInlineBox && box.child != null
      ? SelfScaledInlineBox(child: wrap(box.child!))
      : wrap(box);

  @override
  RenderSelfScaledInlineBox createRenderObject(BuildContext context) {
    // The picture scale follows the text scale.
    MediaQuery.maybeTextScalerOf(context);
    return RenderSelfScaledInlineBox();
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSelfScaledInlineBox renderObject,
  ) {
    MediaQuery.maybeTextScalerOf(context);
    renderObject.updateScale();
  }
}

/// The render object of [SelfScaledInlineBox].
class RenderSelfScaledInlineBox extends RenderProxyBox
    implements HtmlFittingWidth {
  /// The scale the paragraph draws this box at, in the last layout.
  double _scale = 1;

  /// Lays the box out again when the paragraph's scale changed.
  void updateScale() {
    if (pictureScaleOf(this) == _scale) return;
    markNeedsLayout();
    // Its constraints may stay the same. A box of a fixed size in it is a
    // relayout boundary: the text in it, which has another size too, would
    // be laid out only after the line asked for its baseline.
    void visit(RenderObject node) => node.visitChildren((child) {
      visit(child);
      if (child is RenderBox && child.hasSize && child.constraints.isTight) {
        node.markNeedsLayout();
      }
    });
    visit(this);
  }

  /// [constraints] in the paragraph's pixels.
  static BoxConstraints _inner(BoxConstraints constraints, double scale) =>
      scale == 1
      ? constraints
      : BoxConstraints(
          minWidth: _times(constraints.minWidth, scale),
          maxWidth: _times(constraints.maxWidth, scale),
          minHeight: _times(constraints.minHeight, scale),
          maxHeight: _times(constraints.maxHeight, scale),
        );

  /// The length that [scaled] is a [scale]th of. The division and this
  /// product rarely give the exact length back: the nearest short binary
  /// fraction is taken when it is one that does, so a box as wide as its
  /// line stays exactly as wide.
  static double _times(double scaled, double scale) {
    final length = scaled * scale;
    if (!length.isFinite) return length;
    final short = (length * 1024).roundToDouble() / 1024;
    return short / scale == scaled ? short : length;
  }

  @override
  void performLayout() {
    final child = this.child;
    final scale = _scale = pictureScaleOf(this);
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_inner(constraints, scale), parentUsesSize: true);
    size = scale == 1 ? child.size : constraints.constrain(child.size / scale);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final scale = pictureScaleOf(this);
    final size = child.getDryLayout(_inner(constraints, scale));
    return scale == 1 ? size : constraints.constrain(size / scale);
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final scale = pictureScaleOf(this);
    final result = child?.getDryBaseline(_inner(constraints, scale), baseline);
    return result == null ? null : result / scale;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final result = child?.getDistanceToActualBaseline(baseline);
    return result == null ? null : result / _scale;
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final scale = pictureScaleOf(this);
    return super.computeMinIntrinsicWidth(height * scale) / scale;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final scale = pictureScaleOf(this);
    return super.computeMaxIntrinsicWidth(height * scale) / scale;
  }

  @override
  double fittingWidth(double available) {
    final child = this.child;
    if (child == null) return 0;
    final scale = pictureScaleOf(this);
    return htmlFittingWidth(child, available * scale) / scale;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final scale = pictureScaleOf(this);
    return super.computeMinIntrinsicHeight(_times(width, scale)) / scale;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final scale = pictureScaleOf(this);
    return super.computeMaxIntrinsicHeight(_times(width, scale)) / scale;
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(1 / _scale, 1 / _scale, 1);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_scale != 1) transform.multiply(_transform);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _scale == 1
      ? super.hitTestChildren(result, position: position)
      : result.addWithPaintTransform(
          transform: _transform,
          position: position,
          hitTest: (result, position) =>
              super.hitTestChildren(result, position: position),
        );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final old = layer;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: old is TransformLayer ? old : null,
    );
  }
}

/// The scale a paragraph draws [box], in one of its inline boxes, at: the
/// text scale of the text around it, read from the boxes between them. 1
/// inside a [SelfScaledInlineBox] and outside a paragraph's line.
double pictureScaleOf(RenderBox box) {
  var scale = 1.0;
  RenderObject child = box;
  for (
    RenderObject? node = box.parent;
    node != null && node is! RenderSelfScaledInlineBox;
    child = node, node = node.parent
  ) {
    if (node is RenderParagraph) {
      return scale > 0 && scale.isFinite ? scale : 1;
    }
    // A proxy box draws its child as it is.
    if (node is RenderProxyBox) continue;
    final transform = Matrix4.identity();
    node.applyPaintTransform(child, transform);
    scale *= transform.entry(0, 0);
  }
  return 1;
}

/// Whether [box], the child of a [WidgetSpan], is an inline image, through
/// the single-child wrappers around it.
bool isInlineImageBox(Widget box) {
  Widget? widget = box;
  for (var depth = 0; widget != null && depth < 5; depth++) {
    if (widget is InlineImageTextScale) return true;
    if (widget is SelfScaledInlineBox) return false;
    widget = switch (widget) {
      HtmlLinkBox(:final child) => child,
      SingleChildRenderObjectWidget(:final child) => child,
      _ => null,
    };
  }
  return false;
}

/// An image in a line of text, which Flutter draws enlarged by the text
/// scale of the text around it: the text drawn in its place (its `alt`
/// text, a host's placeholder) grows with the image and is not scaled once
/// more.
class InlineImageTextScale extends StatelessWidget {
  /// Shows the inline image [child].
  const InlineImageTextScale({super.key, required this.child});

  /// The image.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.maybeOf(context);
    return data == null
        ? child
        : MediaQuery(
            data: data.copyWith(textScaler: TextScaler.noScaling),
            child: child,
          );
  }
}
