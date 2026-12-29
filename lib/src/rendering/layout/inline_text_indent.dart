import 'dart:math' as math;
import 'dart:ui' as ui show BoxHeightStyle, ParagraphBuilder;

import 'package:flutter/gestures.dart' show HitTestTarget;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../html_build_result.dart' show InlineSpacerSpan;
import 'inline_text_scale.dart';

/// Resolves a `text-indent` [length] against the block's content [width]
/// (percentages; an unbounded width counts as zero, as for the intrinsic
/// sizes).
double resolveTextIndent(CssLength length, double width) {
  final base = width.isFinite ? width : 0.0;
  final px = length.resolve(fontSize: 0, rootFontSize: 0, percentBase: base);
  return px != null && px.isFinite ? px : 0;
}

/// The space `text-indent` takes at the start of the first line: an inline
/// box as wide as [length], a percentage of the paragraph's width resolved
/// during layout. For a negative length ([TextIndentOverhangSpan]) it is as
/// large as the overhang.
class TextIndentSpacer extends LeafRenderObjectWidget {
  /// Creates the indentation of [length].
  const TextIndentSpacer({
    super.key,
    required this.length,
    this.overhang = false,
    this.hanging = false,
  });

  /// The indentation.
  final CssLength length;

  /// Whether this is the distance a line starts before the paragraph's
  /// start edge, not after it.
  final bool overhang;

  /// Whether the paragraph is laid out [length] narrower (`text-indent:
  /// ... hanging`, see [TextIndent.otherLines]), which a percentage of the
  /// block's width has to count in.
  final bool hanging;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTextIndentSpacer(length, overhang, hanging);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTextIndentSpacer).update(length, overhang, hanging);
  }
}

class _RenderTextIndentSpacer extends RenderBox {
  _RenderTextIndentSpacer(this._length, this._overhang, this._hanging);

  CssLength _length;
  bool _overhang;
  bool _hanging;

  void update(CssLength length, bool overhang, bool hanging) {
    if (length == _length && overhang == _overhang && hanging == _hanging) {
      return;
    }
    _length = length;
    _overhang = overhang;
    _hanging = hanging;
    markNeedsLayout();
  }

  double _width(double maxWidth) {
    var width = maxWidth;
    if (_hanging && width.isFinite) {
      // [maxWidth] is what the indentation left of the block's width: with
      // a fixed part f and a share s of the width w, w - f - s * w.
      final fixed = resolveTextIndent(_length, 0);
      final share = resolveTextIndent(_length, 1) - fixed;
      if (share < 1) width = (width + fixed) / (1 - share);
    }
    final indent = resolveTextIndent(_length, width);
    return math.max(0, _overhang && !_hanging ? -indent : indent);
  }

  // An inline box may not be wider than its paragraph, while an overhang
  // may be longer (`text-indent:-9999px`, which hides the text): its height,
  // which has no limit, tells its length too (see TextIndentOverhangSpan).
  Size _sizeFor(BoxConstraints constraints) {
    final width = _width(constraints.maxWidth);
    return constraints.constrain(Size(width, _overhang ? width : 0));
  }

  @override
  void performLayout() {
    size = _sizeFor(constraints);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _sizeFor(constraints);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => 0;

  @override
  double computeMinIntrinsicWidth(double height) => _width(double.infinity);

  @override
  double computeMaxIntrinsicWidth(double height) => _width(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;

  @override
  bool hitTestSelf(Offset position) => false;
}

/// The start of a line that a negative `text-indent` moves towards the
/// start edge: an inline box of negative width, so the line's text and
/// inline boxes start that far before the paragraph's start edge and the
/// line holds that much more text, as in Chrome.
///
/// The text engine advances by a box's width whatever its sign, for line
/// breaking and alignment, for the glyphs it draws and for the boxes it
/// reports, so they all agree. (Text cannot do this: the engine counts a
/// negative advance of a character, a letter spacing, differently for the
/// glyphs and for the boxes.)
class TextIndentOverhangSpan extends InlineSpacerSpan {
  /// The start of a line in a paragraph whose first line starts [length]
  /// (negative) from the start edge, or whose other lines start [length]
  /// after it when it is [hanging].
  TextIndentOverhangSpan(CssLength length, {bool hanging = false})
    : super(
        child: SelfScaledInlineBox(
          child: TextIndentSpacer(
            length: length,
            overhang: true,
            hanging: hanging,
          ),
        ),
      );

  /// The height of the box, on the baseline: the engine leaves a box with
  /// neither a height nor a positive width out of the boxes it reports.
  static const _height = 0.01;

  /// How far back a line starts whose box has the [size].
  static double lengthOf(Size size) => math.max(size.width, size.height);

  // The child is as large as the overhang; its line starts that far back.
  @override
  void build(
    ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    assert(builder.placeholderCount < dimensions!.length);
    builder.addPlaceholder(
      -lengthOf(dimensions![builder.placeholderCount].size),
      _height,
      PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      baselineOffset: _height,
    );
  }
}

/// A paragraph whose first line starts [firstLine] from the start edge
/// and whose other lines start [otherLines] from it: a negative
/// `text-indent` (the hanging bullet of an Outlook or Word list item,
/// `text-indent:-18pt`) or the `hanging` keyword.
///
/// The paragraph is laid out [otherLines] narrower. Its moved lines begin
/// with a [TextIndentOverhangSpan], so the text engine itself starts them
/// [firstLine] minus [otherLines] from the other lines and fills them that
/// much wider; the paragraph is drawn once, with its inline boxes and
/// selection.
///
/// In left-to-right text the moved line starts at negative positions of the
/// paragraph, where Flutter reports text boxes but looks no character up: a
/// link there is hit through this box, while a selection made with a
/// pointer before the paragraph's edge begins at the start of the line, and
/// its handle stays at that edge.
class TextIndent extends SingleChildRenderObjectWidget {
  /// Indents the paragraph in [child].
  const TextIndent({
    super.key,
    required this.firstLine,
    required this.otherLines,
    required this.textDirection,
    required super.child,
  });

  /// Where the first line starts, from the start edge.
  final CssLength firstLine;

  /// Where the other lines start, from the start edge (not negative).
  final CssLength otherLines;

  /// The paragraph's direction: which edge is the start.
  final TextDirection textDirection;

  @override
  RenderTextIndent createRenderObject(BuildContext context) => RenderTextIndent(
    firstLine: firstLine,
    otherLines: otherLines,
    textDirection: textDirection,
  );

  @override
  void updateRenderObject(BuildContext context, RenderTextIndent renderObject) {
    renderObject
      ..firstLine = firstLine
      ..otherLines = otherLines
      ..textDirection = textDirection;
  }
}

/// The render object of [TextIndent].
class RenderTextIndent extends RenderProxyBox {
  /// Creates the indentation.
  RenderTextIndent({
    required this._firstLine,
    required this._otherLines,
    required this._textDirection,
  });

  CssLength _firstLine;
  set firstLine(CssLength value) {
    if (value == _firstLine) return;
    _firstLine = value;
    markNeedsLayout();
  }

  CssLength _otherLines;
  set otherLines(CssLength value) {
    if (value == _otherLines) return;
    _otherLines = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// The inset of the other lines at the current width.
  double _inset = 0;

  /// How far the first line starts from the other lines, in the direction
  /// of the start edge (negative: towards the start).
  double _shift = 0;

  double _insetFor(double width) =>
      math.max(0, resolveTextIndent(_otherLines, width));

  /// How far the first line starts from the other lines at [width]
  /// (never after them).
  double _shiftFor(double width) =>
      math.min(0, resolveTextIndent(_firstLine, width) - _insetFor(width));

  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  Offset get _childOffset =>
      Offset(_textDirection == TextDirection.ltr ? _inset : 0, 0);

  /// Where the first line starts relative to the other lines, towards the
  /// end edge (negative: towards the start); 0 when it is not moved.
  @visibleForTesting
  double get debugFirstLineShift => _shift;

  /// How far the first line starts before this box, towards the start edge.
  double get overhang => math.max(0, -_inset - _shift);

  /// Where the other lines start, from the start edge.
  @visibleForTesting
  double get debugOtherLinesInset => _inset;

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(height) ?? 0) + _insetFor(double.infinity);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) + _insetFor(double.infinity);

  BoxConstraints _childConstraints(BoxConstraints constraints, double inset) =>
      constraints.deflate(EdgeInsets.only(left: inset));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final inset = _insetFor(constraints.maxWidth);
    final size = child.getDryLayout(_childConstraints(constraints, inset));
    return constraints.constrain(Size(size.width + inset, size.height));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(
    _childConstraints(constraints, _insetFor(constraints.maxWidth)),
    baseline,
  );

  @override
  void performLayout() {
    final child = this.child;
    _inset = _insetFor(constraints.maxWidth);
    _shift = _shiftFor(constraints.maxWidth);
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(constraints, _inset), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width + _inset, child.size.height),
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = _childOffset;
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + _childOffset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // A moved line may be drawn outside this box (a hanging bullet in the
    // margin): it is hit where it is drawn.
    final paragraph = _shift == 0 ? null : _paragraph();
    if (paragraph != null &&
        position.dy >= 0 &&
        position.dy < size.height &&
        result.addWithPaintTransform(
          transform: paragraph.getTransformTo(this),
          position: position,
          hitTest: (result, transformed) =>
              _hitTestMovedLine(paragraph, result, transformed),
        )) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return super.hitTest(result, position: position);
  }

  /// Hits what the moved lines of [paragraph] draw at [position], before
  /// the paragraph's start edge: a paragraph is not hit outside its box,
  /// and the text engine maps a position left of it to the line's start, so
  /// the characters are found by their boxes.
  bool _hitTestMovedLine(
    RenderParagraph paragraph,
    BoxHitTestResult result,
    Offset position,
  ) {
    final width = paragraph.size.width;
    final (start, end) = _textDirection == TextDirection.ltr
        ? (_shift, 0.0)
        : (width, width - _shift);
    if (position.dx < start || position.dx > end) return false;
    final boxes = <RenderBox>[];
    paragraph.visitChildren((child) => boxes.add(child as RenderBox));
    // The inline boxes, last painted first (the paragraph's own inline
    // child hit test is protected).
    for (final box in boxes.reversed) {
      final offset = (box.parentData! as TextParentData).offset;
      if (offset == null) continue;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            box.hitTest(result, position: transformed),
      );
      if (hit) return _hitParagraph(paragraph, result, position);
    }
    final text = paragraph.text;
    final length = text.toPlainText(includeSemanticsLabels: false).length;
    // From the start of the line at [position]: the lower of the offsets at
    // its two ends, whatever the direction of its text.
    int offsetAt(double x) =>
        paragraph.getPositionForOffset(Offset(x, position.dy)).offset;
    final from = math.min(offsetAt(_shift), offsetAt(width - _shift));
    for (var i = from; i < length && i < from + 1024; i++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
        boxHeightStyle: ui.BoxHeightStyle.max,
      );
      if (boxes.isEmpty) continue;
      if (boxes.first.top > position.dy) break;
      if (!boxes.any((box) => box.toRect().contains(position))) continue;
      final span = text.getSpanForPosition(TextPosition(offset: i));
      if (span is! HitTestTarget) return false;
      result.add(HitTestEntry(span as HitTestTarget));
      return _hitParagraph(paragraph, result, position);
    }
    return false;
  }

  /// Adds [paragraph] and the boxes around it, hit at [position], to
  /// [result]: they are as large as the paragraph, which the line is drawn
  /// outside of.
  bool _hitParagraph(
    RenderParagraph paragraph,
    BoxHitTestResult result,
    Offset position,
  ) {
    RenderObject? node = paragraph;
    while (node is RenderBox && !identical(node, this)) {
      result.add(BoxHitTestEntry(node, position));
      node = node.parent;
    }
    return true;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _childOffset,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}
