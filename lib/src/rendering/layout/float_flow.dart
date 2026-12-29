import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../widget/html_ink_overflow.dart';
import 'block_column.dart';
import 'dry_baseline.dart';
import 'percent_boxes.dart' show PercentMathSides;
import 'positioned_box.dart';

/// The blocks of a CSS block formatting context and the floats among them
/// (CSS 2.1 §9.5).
///
/// A child wrapped in a [FloatFlowItem] with a `float` side is a float,
/// placed like a browser places it: on its side, beside the floats already
/// there, below them when the line has no room left, never above an earlier
/// float. Every other child is a block of the flow, placed top to bottom:
///
/// - a block whose content takes part in the flow ([CssFloatParticipant]: a
///   paragraph that wraps around floats ([FloatWrapText]-like), or a nested
///   flow, through any padding and proxy boxes around it) is as wide as the
///   flow and its line boxes are shortened next to the floats, line by line;
///   the floats placed inside a nested flow stay in this one and the blocks
///   after it wrap around them too;
/// - a block that must not overlap floats ([FloatAvoider]: a table, a block
///   image, a box with its own formatting context) sits beside them when it
///   fits, else below them;
/// - any other block sits beside the floats next to its top edge, narrowed
///   to the space between them.
///
/// A [FloatFlowItem] with `clear` starts below the floats of those sides.
/// [CssMarginGap]s between the blocks are collapsed margins; a negative one
/// moves the next block up.
///
/// The flow is a formatting root unless the flow around it lays it out as a
/// participant: then its box ends at its last block, and the floats that
/// reach lower overhang it and stay beside the blocks after it, as the
/// floats of a box without its own formatting context do. The flow around
/// it paints and hits them ([CssFloatParticipant.painter]): the backgrounds
/// of the blocks after its own do not cover them.
///
/// The default constructor treats the first child as a float as well
/// ([right], [floatWidth]); [FloatFlow.column] does not.
class FloatFlow extends MultiChildRenderObjectWidget {
  /// A flow whose first child is a float.
  const FloatFlow({
    super.key,
    this.floatWidth,
    required this.right,
    this.exactWidth = false,
    required super.children,
  }) : leadingFloat = true;

  /// A flow of blocks and [FloatFlowItem] floats in document order.
  const FloatFlow.column({super.key, required super.children})
    : floatWidth = null,
      right = false,
      exactWidth = false,
      leadingFloat = false;

  /// The first float's known width: a legacy `align` table's, kept to at
  /// most half the line, or with [exactWidth] a CSS float's, kept to the
  /// line. Null sizes the float to its own (intrinsic) width, up to the
  /// line.
  final double? floatWidth;

  /// Whether the first float floats right.
  final bool right;

  /// Whether [floatWidth] is the first float's CSS width rather than an
  /// estimate kept to half the line.
  final bool exactWidth;

  /// Whether the first child is a float without a [FloatFlowItem].
  final bool leadingFloat;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderFloatFlow(
    floatWidth: floatWidth,
    right: right,
    exactWidth: exactWidth,
    leadingFloat: leadingFloat,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as RenderFloatFlow)
      ..floatWidth = floatWidth
      ..right = right
      ..exactWidth = exactWidth
      ..leadingFloat = leadingFloat;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('floatWidth', floatWidth, ifNull: 'intrinsic'))
      ..add(
        FlagProperty('right', value: right, ifTrue: 'right', ifFalse: 'left'),
      );
  }
}

/// The CSS `clear` sides of a block or float in a [FloatFlow].
enum FloatClear {
  /// Clears no float.
  none,

  /// Starts below the left floats.
  left,

  /// Starts below the right floats.
  right,

  /// Starts below every float.
  both;

  /// The value of a CSS `clear` keyword, or [none].
  static FloatClear parse(String? value) => switch (value) {
    'left' => left,
    'right' => right,
    'both' || 'all' => both,
    _ => none,
  };

  /// Whether a float on [side] (`left` or `right`) is cleared.
  bool clears(String side) =>
      this == both || (side == 'left' ? this == left : this == right);
}

/// Places a child of a [FloatFlow]: as another float ([float] is `left` or
/// `right`), or as a block that clears floats ([clear]).
///
/// A float is [width] px wide, or [widthFactor] of the flow's width plus
/// [extraWidth] px, or with neither its own (shrink-to-fit) width up to the
/// flow's. [marginTop] and [marginBottom] are its vertical margins: the
/// child is drawn that much below the float's top, and a negative margin
/// makes the area the float takes in the flow smaller.
class FloatFlowItem extends ParentDataWidget<FloatFlowParentData> {
  /// Configures [child] in its [FloatFlow].
  const FloatFlowItem({
    super.key,
    this.float,
    this.width,
    this.widthFactor,
    this.extraWidth = 0,
    this.halfLine = false,
    this.marginTop = 0,
    this.marginBottom = 0,
    this.flowMargins,
    this.clear = FloatClear.none,
    this.anchored = false,
    required super.child,
  });

  /// Whether the float was met inside the text of the paragraph before it
  /// in the flow: it is placed at the top of the line that holds its
  /// anchor ([floatAnchorMark]), or below that line when it does not fit
  /// beside the line's content before it, and the paragraph's lines from
  /// there on wrap around it (CSS 2.1 §9.5.1, rule 6).
  final bool anchored;

  /// The float's side, or null for a block of the flow.
  final String? float;

  /// The float's width, or null to size it by [widthFactor] or to its
  /// content.
  final double? width;

  /// The float's width as a fraction of the flow's width.
  final double? widthFactor;

  /// Fixed px added to a [widthFactor] width (padding, borders, margins).
  final double extraWidth;

  /// Whether [width] is an estimate kept to at most half the line (a
  /// legacy `align` table).
  final bool halfLine;

  /// The float's top margin; negative values pull it up.
  final double marginTop;

  /// The float's bottom margin; negative values shorten its area.
  final double marginBottom;

  /// Margins to resolve against the full flow width. When supplied, the
  /// child sizes itself against the full flow width as well.
  final PercentMathSides? flowMargins;

  /// The floats this float or block starts below.
  final FloatClear clear;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FloatFlowParentData;
    if (data.float == float &&
        data.width == width &&
        data.widthFactor == widthFactor &&
        data.extraWidth == extraWidth &&
        data.halfLine == halfLine &&
        data.marginTop == marginTop &&
        data.marginBottom == marginBottom &&
        data.flowMargins == flowMargins &&
        data.clear == clear &&
        data.anchored == anchored) {
      return;
    }
    data
      ..float = float
      ..width = width
      ..widthFactor = widthFactor
      ..extraWidth = extraWidth
      ..halfLine = halfLine
      ..marginTop = marginTop
      ..marginBottom = marginBottom
      ..flowMargins = flowMargins
      ..clear = clear
      ..anchored = anchored;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => FloatFlow;
}

/// A block that must not overlap floats (CSS 2.1 §9.5: a table, a
/// block-level replaced element or a box with its own formatting context):
/// in a [FloatFlow] it moves below the floats when it is wider than the
/// space beside them. Elsewhere it changes nothing.
///
/// Its width is [width] px, or [fraction] of the flow's width, or with
/// neither its min-content width (it shrinks to the space beside the
/// floats).
class FloatAvoider extends SingleChildRenderObjectWidget {
  /// Marks [child] as a block that avoids floats.
  const FloatAvoider({super.key, this.width, this.fraction, super.child});

  /// The block's width in px, margins included.
  final double? width;

  /// The block's width as a fraction of the flow's width.
  final double? fraction;

  @override
  RenderFloatAvoider createRenderObject(BuildContext context) =>
      RenderFloatAvoider(width: width, fraction: fraction);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFloatAvoider renderObject,
  ) {
    renderObject
      ..width = width
      ..fraction = fraction;
  }
}

/// The render object of a [FloatAvoider].
class RenderFloatAvoider extends RenderProxyBox {
  /// Creates the marker.
  RenderFloatAvoider({double? width, double? fraction})
    : _width = width, // ignore: prefer_initializing_formals
      _fraction = fraction; // ignore: prefer_initializing_formals

  double? _width;
  set width(double? value) {
    if (value == _width) return;
    _width = value;
    parent?.markNeedsLayout();
  }

  double? _fraction;
  set fraction(double? value) {
    if (value == _fraction) return;
    _fraction = value;
    parent?.markNeedsLayout();
  }

  /// The width the block needs in a flow [flowWidth] px wide.
  double requiredWidth(double flowWidth) {
    final fixed = _width;
    if (fixed != null) return fixed;
    final fraction = _fraction;
    if (fraction != null && flowWidth.isFinite) return fraction * flowWidth;
    return getMinIntrinsicWidth(double.infinity);
  }
}

/// One float of a block formatting context as a box of that context sees
/// it: its margin box ([rect], in the box's coordinates) and its side.
@immutable
class CssFloatArea {
  /// A float on [side] (`left` or `right`) taking [rect].
  const CssFloatArea(this.rect, this.side);

  /// The float's margin box.
  final Rect rect;

  /// `left` or `right`.
  final String side;

  /// This area moved by [offset].
  CssFloatArea shift(Offset offset) => CssFloatArea(rect.shift(offset), side);

  @override
  bool operator ==(Object other) =>
      other is CssFloatArea && other.rect == rect && other.side == side;

  @override
  int get hashCode => Object.hash(rect, side);

  @override
  String toString() => 'CssFloatArea($side, $rect)';
}

/// A float a [CssFloatParticipant] placed and passes on to the flow around
/// it: its [area], and the render [box] drawn at [boxOffset] (both in the
/// participant's coordinates).
@immutable
class CssCarriedFloat {
  /// Creates the record.
  const CssCarriedFloat(this.area, this.box, this.boxOffset);

  /// The float's margin box and side.
  final CssFloatArea area;

  /// The float's render box.
  final RenderBox box;

  /// Where [box] is drawn.
  final Offset boxOffset;

  /// Whether [position] is in the float's margin box or its render box.
  bool contains(Offset position) =>
      area.rect.contains(position) || (boxOffset & box.size).contains(position);

  /// This record moved by [offset].
  CssCarriedFloat shift(Offset offset) =>
      CssCarriedFloat(area.shift(offset), box, boxOffset + offset);
}

/// A render box whose content flows around floats placed outside it, in
/// the block formatting context of an enclosing [FloatFlow].
///
/// The enclosing flow sets [floatExclusions] before each layout
/// ([joinFlow]): the floats of the context in this box's coordinates. While
/// they are set the box is not a formatting root: it shortens its lines next
/// to them and, after layout, reports in [carriedFloats] the floats placed
/// inside it, which the enclosing flow places the content after it around.
///
/// CSS 2.1 Appendix E paints the blocks of a whole formatting context first,
/// then its floats, then its positioned boxes. A box with a [painter] paints
/// only its blocks; the painter has it paint the rest once every block is
/// painted ([paintFloats], [paintPositioned]) and tests hits in the reverse
/// order.
mixin CssFloatParticipant on RenderBox {
  List<CssFloatArea>? _floatExclusions;

  /// The floats this box's content flows around, in its coordinates; null
  /// when no enclosing flow lays it out (it is then a formatting root).
  List<CssFloatArea>? get floatExclusions => _floatExclusions;

  CssFloatParticipant? _painter;

  /// The box around this one that paints and hits its floats and positioned
  /// boxes; null when it does so itself: a formatting root, or a box inside
  /// a paint layer of its own ([CssFloatScope]).
  CssFloatParticipant? get painter => _painter;

  bool _holdsFloats = false;

  /// Whether this box reaches down to its floats although it takes part in
  /// the flow around it ([CssFloatScope.clipped]): the content after it then
  /// starts [floatOverhang] above its bottom.
  bool get holdsFloats => _holdsFloats;

  /// Takes part in the flow around this box, beside [floats].
  void joinFlow(
    List<CssFloatArea> floats, {
    CssFloatParticipant? painter,
    bool holdsFloats = false,
  }) => _join(floats, painter, holdsFloats);

  /// Leaves the flow this box took part in: it is a formatting root again.
  void leaveFlow() => _join(null, null, false);

  void _join(
    List<CssFloatArea>? floats,
    CssFloatParticipant? painter,
    bool holdsFloats,
  ) {
    if (!identical(painter, _painter)) {
      _painter = painter;
      markNeedsPaint();
    }
    if (holdsFloats == _holdsFloats && listEquals(floats, _floatExclusions)) {
      return;
    }
    _holdsFloats = holdsFloats;
    _floatExclusions = floats;
    markNeedsLayout();
  }

  /// The floats placed inside this box at its last layout, in its
  /// coordinates, that the enclosing flow carries on.
  List<CssCarriedFloat> get carriedFloats => const [];

  /// How far a box that [holdsFloats] reached below the end of its flow at
  /// its last layout, down to its floats.
  double get floatOverhang => 0;

  /// Whether [paintPositioned] paints anything.
  bool get holdsPositioned => false;

  /// Tells the [painter] that the positioned boxes in this box may have
  /// changed (this box was laid out).
  void positionedChanged() => _painter?.positionedChanged();

  /// Paints the floats of this box, drawn at [offset], for its [painter].
  void paintFloats(PaintingContext context, Offset offset) {}

  /// Paints the positioned boxes of this box, drawn at [offset], for its
  /// [painter].
  void paintPositioned(PaintingContext context, Offset offset) {}

  /// Hits what [paintFloats] paints.
  bool hitTestFloats(BoxHitTestResult result, {required Offset position}) =>
      false;

  /// Hits what [paintPositioned] paints.
  bool hitTestPositioned(BoxHitTestResult result, {required Offset position}) =>
      false;

  /// Where the first line box of this box's content starts at its last
  /// layout, from its left edge: further in when a float beside it
  /// shortens it (a list item's outside marker hangs before it).
  double get firstLineStart => 0;

  /// The height this box would take laid out under [constraints] with
  /// [floats] as its [floatExclusions], measured without laying it out
  /// (dry layout and intrinsic heights before the enclosing flow first
  /// laid it out), or null when it cannot tell: the flow then estimates it
  /// as a block beside the floats.
  double? dryHeightBeside(
    BoxConstraints constraints,
    List<CssFloatArea> floats,
  ) => null;
}

/// [box], the border box of a block with [style] that must not overlap
/// floats, marked with the width it needs (its CSS `width` and
/// horizontal margins; with an auto width, its min-content width).
Widget avoidingFloats(Widget box, HtmlStyle style, double rootFontSize) {
  final width = style.width;
  final fontSize = style.resolvedFontSize;
  double px(CssLength? length) {
    if (length == null || length.isAuto || length.hasPercentage) return 0;
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return value != null && value.isFinite && value > 0 ? value : 0;
  }

  if (width == null || width.isAuto || width.isCalc) {
    return FloatAvoider(child: box);
  }
  if (width.unit == CssLengthUnit.percent) {
    return FloatAvoider(fraction: width.value / 100, child: box);
  }
  double border(CssBorderSide? side) =>
      side == null || side.style.isNone || !side.width.isFinite
      ? 0
      : math.max(0.0, side.width);
  final edges =
      style.boxSizing == CssBoxSizing.borderBox ||
          style.display == CssDisplay.table
      ? 0.0
      : px(style.padding?.left) +
            px(style.padding?.right) +
            border(style.borders?.left) +
            border(style.borders?.right);
  return FloatAvoider(
    width: px(width) + edges + px(style.margin?.left) + px(style.margin?.right),
    child: box,
  );
}

/// The parent data of a [FloatFlow]'s children (see [FloatFlowItem]).
class FloatFlowParentData extends ContainerBoxParentData<RenderBox> {
  /// The float's side, or null for a block.
  String? float;

  /// The float's width, or null for its own.
  double? width;

  /// The float's width as a fraction of the flow's.
  double? widthFactor;

  /// Fixed px added to a [widthFactor] width.
  double extraWidth = 0;

  /// Whether [width] is kept to at most half the line.
  bool halfLine = false;

  /// The float's top margin.
  double marginTop = 0;

  /// The float's bottom margin.
  double marginBottom = 0;

  /// The float's margins to resolve against the width of its flow.
  PercentMathSides? flowMargins;

  /// The floats the child starts below.
  FloatClear clear = FloatClear.none;

  /// Whether the float is anchored in the paragraph before it
  /// ([FloatFlowItem.anchored]).
  bool anchored = false;

  /// The part of the block that takes part in the flow, as last laid out.
  CssFloatParticipant? participant;

  /// The order of the paint layer the child is in, or null for a child
  /// painted with the blocks or the floats.
  int? layer;
}

const _epsilon = 1e-6;

/// The [FloatAvoider] that [child] is, or wraps in single-child proxies
/// (semantics, link regions), or null.
RenderFloatAvoider? _avoiderOf(RenderBox child) {
  RenderObject? node = child;
  for (var depth = 0; node != null && depth < 8; depth++) {
    if (node is RenderFloatAvoider) return node;
    if (node is! RenderProxyBox) return null;
    node = node.child;
  }
  return null;
}

/// Who paints the floats of a [CssFloatParticipant], from the boxes between
/// it and the flow around it.
enum CssFloatScope {
  /// The flow around it: the boxes between them only add their own
  /// decoration.
  flow,

  /// The participant itself, over its own blocks: a box between them is
  /// painted in a layer of its own (`position:relative`, `opacity`), its
  /// floats with it. They overhang it all the same.
  layer,

  /// The participant itself, and its box reaches down to its floats: a box
  /// between them would cut them off (a clip) or is not the flow's to paint
  /// past (a repaint boundary, an effect of a host widget).
  clipped,
}

/// The [CssFloatParticipant] that [child] is, or holds through proxy and
/// padding boxes, with its offset in [child] (known before layout) and who
/// paints its floats; null when the chain ends in anything else or in a
/// [FloatAvoider].
(CssFloatParticipant, Offset, CssFloatScope)? cssFloatParticipantIn(
  RenderBox child,
) {
  RenderObject? node = child;
  var offset = Offset.zero;
  var scope = CssFloatScope.flow;
  for (var depth = 0; node != null && depth < 32; depth++) {
    if (node is RenderFloatAvoider) return null;
    if (node is CssFloatParticipant) return (node, offset, scope);
    if (node is RenderPadding) {
      final padding = node.padding.resolve(node.textDirection);
      offset += Offset(padding.left, padding.top);
      node = node.child;
    } else if (node is RenderProxyBox) {
      final own = RenderFloatFlow._scopeOf(node);
      if (own.index > scope.index) scope = own;
      node = node.child;
    } else {
      return null;
    }
  }
  return null;
}

/// The bounds of [box] with the floats that overhang the part of it that
/// takes part in a flow: what its semantics node covers, so the content of
/// those floats lies inside it.
Rect cssBoundsWithFloats(RenderBox box) {
  var bounds = Offset.zero & box.size;
  if (cssFloatParticipantIn(box) case (final participant, _, _)?) {
    final carried = participant.carriedFloats;
    if (carried.isEmpty) return bounds;
    final at = _offsetIn(participant, box);
    for (final float in carried) {
      bounds = bounds.expandToInclude(float.area.rect.shift(at));
    }
  }
  return bounds;
}

/// Adds the boxes from [node] up to [ancestor] (not itself) to [result],
/// innermost first, as if the hit at [position] in [ancestor] had come
/// through them: a link's listener among them reports it.
void cssAddHitPath(
  BoxHitTestResult result,
  RenderBox node,
  RenderBox ancestor,
  Offset position,
) {
  RenderObject? current = node;
  while (current != null && !identical(current, ancestor)) {
    if (current case final RenderBox box) {
      result.addWithPaintTransform(
        transform: box.getTransformTo(ancestor),
        position: position,
        hitTest: (result, local) {
          result.add(BoxHitTestEntry(box, local));
          return true;
        },
      );
    }
    current = current.parent;
  }
}

/// The padding of the [RenderPadding]s from [child] down to [target], its
/// participant (see [cssFloatParticipantIn]), or null when [target] is not
/// reached through padding and proxy boxes.
EdgeInsets? _insetsOf(RenderBox child, RenderObject target) {
  RenderObject? node = child;
  var insets = EdgeInsets.zero;
  for (var depth = 0; node != null && depth < 32; depth++) {
    if (identical(node, target)) return insets;
    if (node is RenderPadding) {
      insets += node.padding.resolve(node.textDirection);
      node = node.child;
    } else if (node is RenderProxyBox) {
      node = node.child;
    } else {
      return null;
    }
  }
  return null;
}

/// The offset of [node] in its ancestor [ancestor], from the laid-out
/// offsets of the boxes between them.
Offset cssOffsetIn(RenderObject node, RenderObject ancestor) =>
    _offsetIn(node, ancestor);

Offset _offsetIn(RenderObject node, RenderObject ancestor) {
  var offset = Offset.zero;
  RenderObject? current = node;
  while (current != null && !identical(current, ancestor)) {
    final data = current.parentData;
    if (data is BoxParentData) offset += data.offset;
    current = current.parent;
  }
  return offset;
}

bool _isInside(RenderObject node, RenderObject ancestor) {
  RenderObject? current = node;
  while (current != null && !identical(current, ancestor)) {
    current = current.parent;
  }
  return current != null;
}

/// The character that marks where an anchored float
/// ([FloatFlowItem.anchored]) was met in the text of the paragraph before
/// it: U+2063 INVISIBLE SEPARATOR, which draws nothing and, like a letter,
/// adds no line break opportunity.
const floatAnchorMark = '⁣';

/// The line holding a float's anchor, in the coordinates of the paragraph
/// box: the line box's [top] and [bottom], and [before], how wide the
/// line's content before the anchor is.
typedef CssFloatAnchorLine = ({double top, double bottom, double before});

/// A participant whose text holds the anchors of floats
/// ([floatAnchorMark]).
mixin CssFloatAnchorHost on CssFloatParticipant {
  /// The lines holding the float anchors of the text as laid out, in text
  /// order (null for an anchor that is not drawn).
  List<CssFloatAnchorLine?> get floatAnchors;
}

/// A float placed by [RenderFloatFlow._run].
class _Placed {
  _Placed(
    this.rect,
    this.side, {
    required this.sized,
    this.external = false,
    this.carried,
  });

  /// The float's margin box.
  final Rect rect;
  final String side;

  /// Whether the float has a known width (not sized to its content).
  final bool sized;

  /// Whether the float belongs to the flow around this one.
  final bool external;

  /// The float's box and where it is drawn, for the flow around this one.
  final CssCarriedFloat? carried;

  bool overlaps(double top, double bottom) =>
      rect.top < bottom - _epsilon && rect.bottom > top + _epsilon;
}

/// How [RenderFloatFlow._run] sizes its children.
enum _Measure {
  /// Real layout.
  layout,

  /// Dry layout: the children's dry layouts, as a real layout would size
  /// them.
  dry,

  /// Intrinsic heights.
  intrinsic,
}

/// The render object of a [FloatFlow].
class RenderFloatFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FloatFlowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FloatFlowParentData>,
        CssFloatParticipant {
  /// Creates the flow; see [FloatFlow].
  RenderFloatFlow({
    required double? floatWidth,
    required bool right,
    bool exactWidth = false,
    bool leadingFloat = true,
  }) : _floatWidth = floatWidth, // ignore: prefer_initializing_formals
       _right = right, // ignore: prefer_initializing_formals
       _exactWidth = exactWidth, // ignore: prefer_initializing_formals
       _leadingFloat = leadingFloat; // ignore: prefer_initializing_formals

  double? _floatWidth;
  set floatWidth(double? value) {
    if (value == _floatWidth) return;
    _floatWidth = value;
    markNeedsLayout();
  }

  bool _right;
  set right(bool value) {
    if (value == _right) return;
    _right = value;
    markNeedsLayout();
  }

  bool _exactWidth;
  set exactWidth(bool value) {
    if (value == _exactWidth) return;
    _exactWidth = value;
    markNeedsLayout();
  }

  bool _leadingFloat;
  set leadingFloat(bool value) {
    if (value == _leadingFloat) return;
    _leadingFloat = value;
    markNeedsLayout();
  }

  /// Who paints the floats inside [node], a box between a flow and a part
  /// of it.
  static CssFloatScope _scopeOf(RenderProxyBox node) => switch (node) {
    RenderCssRelativePosition() ||
    RenderCssOutlineLayer() ||
    RenderOpacity() => CssFloatScope.layer,
    RenderClipRect() ||
    RenderClipRRect() ||
    RenderClipOval() ||
    RenderClipPath() ||
    RenderPhysicalModel() ||
    RenderPhysicalShape() ||
    RenderTransform() ||
    RenderFractionalTranslation() ||
    RenderAnimatedOpacity() ||
    RenderOffstage() ||
    RenderIgnorePointer() ||
    RenderAbsorbPointer() => CssFloatScope.clipped,
    _ when node.isRepaintBoundary || node.alwaysNeedsCompositing =>
      CssFloatScope.clipped,
    _ => CssFloatScope.flow,
  };

  // The floats of this flow and of the participants in it, as the flow
  // around this one sees them (when it lays this one out as a participant).
  List<CssCarriedFloat> _carried = const [];

  double _floatOverhang = 0;

  @override
  List<CssCarriedFloat> get carriedFloats => _carried;

  @override
  double get floatOverhang => _floatOverhang;

  double _firstLineStart = 0;

  @override
  double get firstLineStart => _firstLineStart;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FloatFlowParentData) {
      child.parentData = FloatFlowParentData();
    }
  }

  /// The side of [child] when it is a float, else null.
  String? _floatSide(RenderBox child) {
    final data = child.parentData! as FloatFlowParentData;
    if (data.float != null) return data.float;
    if (_leadingFloat && identical(child, firstChild)) {
      return _right ? 'right' : 'left';
    }
    return null;
  }

  /// The width [child], a float, may take in a line [width] px wide, and
  /// whether it has a known width.
  (double, bool) _floatSlot(RenderBox child, double width) {
    final data = child.parentData! as FloatFlowParentData;
    if (data.flowMargins != null && width.isFinite) return (width, true);
    final first = data.float == null;
    final fixed = first ? _floatWidth : data.width;
    final half = first ? !_exactWidth : data.halfLine;
    if (fixed != null) {
      if (!width.isFinite) return (fixed, true);
      return (math.min(fixed, half ? width / 2 : width), true);
    }
    final factor = data.widthFactor;
    if (factor != null && width.isFinite) {
      return (
        math.max(0.0, math.min(factor * width + data.extraWidth, width)),
        true,
      );
    }
    final own = child.getMaxIntrinsicWidth(double.infinity);
    return (width.isFinite ? math.min(own, width) : own, false);
  }

  /// The dry height of [box], a block of this flow at [y] that holds the
  /// participant [target], with [target]'s lines beside [floats]
  /// ([CssFloatParticipant.dryHeightBeside]), or null when [target]
  /// cannot tell it. The boxes between [box] and [target] (padding,
  /// borders) add what they add without floats.
  static double? _dryHeightBeside(
    RenderBox box,
    CssFloatParticipant target,
    double width,
    double y,
    List<_Placed> floats,
  ) {
    final insets = _insetsOf(box, target);
    if (insets == null) return null;
    final inner = BoxConstraints.tightFor(
      width: math.max(0.0, width - insets.horizontal),
    );
    final origin = Offset(insets.left, y + insets.top);
    final height = target.dryHeightBeside(inner, [
      for (final float in floats)
        if (float.rect.bottom > origin.dy + _epsilon)
          CssFloatArea(float.rect, float.side).shift(-origin),
    ]);
    if (height == null) return null;
    if (identical(box, target)) return height;
    final around =
        box.getDryLayout(BoxConstraints.tightFor(width: width)).height -
        target.getDryLayout(inner).height;
    return math.max(0.0, height + around);
  }

  /// Lays out every child for [width] (or measures them, see [_Measure]);
  /// returns the flow's height, its floats included. Offsets, [floatOverhang]
  /// and [carriedFloats] are written only for a real layout;
  /// a measuring run reports each child's estimated position and
  /// constraints to [place] instead.
  double _run(
    double width,
    _Measure measure, {
    void Function(RenderBox child, Offset offset, BoxConstraints constraints)?
    place,
    List<CssFloatArea>? exclusions,
  }) {
    final layout = measure == _Measure.layout;
    final floats = <_Placed>[];
    final incoming =
        exclusions ?? (measure == _Measure.intrinsic ? null : floatExclusions);
    var floatTop = double.negativeInfinity;
    if (incoming != null) {
      for (final area in incoming) {
        floats.add(_Placed(area.rect, area.side, sized: true, external: true));
        floatTop = math.max(floatTop, area.rect.top);
      }
    }
    if (firstChild == null) {
      if (layout) {
        _carried = const [];
        _floatOverhang = 0;
      }
      return 0;
    }
    if (!width.isFinite) width = computeMaxIntrinsicWidth(double.infinity);

    double clearance(FloatClear clear) {
      var y = double.negativeInfinity;
      if (clear == FloatClear.none) return y;
      for (final float in floats) {
        if (clear.clears(float.side)) y = math.max(y, float.rect.bottom);
      }
      return y;
    }

    // The space between the floats next to the band [top, bottom).
    ({double left, double right, double? bottom, bool sized}) band(
      double top,
      double bottom,
    ) {
      var left = 0.0;
      var right = width;
      double? lowest;
      var sized = true;
      for (final float in floats) {
        if (!float.overlaps(top, bottom)) continue;
        if (float.side == 'left') {
          left = math.max(left, float.rect.right);
        } else {
          right = math.min(right, float.rect.left);
        }
        lowest = math.max(lowest ?? double.negativeInfinity, float.rect.bottom);
        sized = sized && float.sized;
      }
      return (left: left, right: right, bottom: lowest, sized: sized);
    }

    // The nearest float bottom below [y] among the floats next to it.
    double? nextBottom(double y) {
      double? next;
      for (final float in floats) {
        if (float.rect.top <= y + _epsilon &&
            float.rect.bottom > y + _epsilon) {
          next = math.min(next ?? double.infinity, float.rect.bottom);
        }
      }
      return next;
    }

    void setOffset(RenderBox child, Offset offset) =>
        (child.parentData! as FloatFlowParentData).offset = offset;

    // Has [target], the part of [child] that takes part in this flow, or
    // null, join it before [child] is laid out; the one before leaves it.
    void join(
      RenderBox child,
      CssFloatParticipant? target, [
      List<CssFloatArea> areas = const [],
      CssFloatScope scope = CssFloatScope.flow,
    ]) {
      final data = child.parentData! as FloatFlowParentData;
      final before = data.participant;
      data.participant = target;
      final leaves =
          before != null &&
          !identical(before, target) &&
          _isInside(before, child);
      if (target == null && !leaves) return;
      invokeLayoutCallback<BoxConstraints>((_) {
        if (leaves) before.leaveFlow();
        target?.joinFlow(
          areas,
          painter: scope == CssFloatScope.flow ? this : null,
          holdsFloats: scope == CssFloatScope.clipped,
        );
      });
    }

    double heightFor(RenderBox child, double childWidth) {
      final constraints = BoxConstraints.tightFor(width: childWidth);
      switch (measure) {
        case _Measure.layout:
          join(child, null);
          child.layout(constraints, parentUsesSize: true);
          return child.size.height;
        case _Measure.dry:
          return child.getDryLayout(constraints).height;
        case _Measure.intrinsic:
          return child.getMaxIntrinsicHeight(childWidth);
      }
    }

    // Places [child], a float, no higher than [minTop]; an [anchor] float
    // goes on its anchor's line when it fits beside the line's content
    // before the anchor, else below that line.
    void placeFloat(
      RenderBox child,
      double minTop, {
      CssFloatAnchorLine? anchor,
    }) {
      final data = child.parentData! as FloatFlowParentData;
      final side = _floatSide(child)!;
      final (slot, sized) = _floatSlot(child, width);
      final constraints = BoxConstraints(maxWidth: slot);
      final Size size;
      switch (measure) {
        case _Measure.layout:
          join(child, null);
          child.layout(constraints, parentUsesSize: true);
          size = child.size;
        case _Measure.dry:
          size = child.getDryLayout(constraints);
        case _Measure.intrinsic:
          if (data.flowMargins != null) {
            size = child.getDryLayout(constraints);
          } else {
            final w = math.min(
              child.getMaxIntrinsicWidth(double.infinity),
              slot,
            );
            size = Size(w, child.getMaxIntrinsicHeight(w));
          }
      }
      // The margin box: a negative margin makes the float's area
      // smaller than its box.
      final margins =
          data.flowMargins?.resolve(width) ??
          EdgeInsets.only(top: data.marginTop, bottom: data.marginBottom);
      final areaWidth = math.max(0.0, size.width + margins.horizontal);
      final areaHeight = math.max(0.0, size.height + margins.vertical);
      // A float's top is not above an earlier float's, nor above the
      // content before it; it moves down until the line has room.
      var top = math.max(math.max(minTop, floatTop), clearance(data.clear));
      // The engine rounds a line's ascent: the anchor's line may start a
      // fraction of a pixel above the content's top.
      if (anchor != null && anchor.top > top - 1) {
        top = math.max(top, anchor.top);
        final line = band(anchor.top, math.max(anchor.bottom, anchor.top + 1));
        if (anchor.before + areaWidth > line.right - line.left + 0.5) {
          top = anchor.bottom;
        }
      }
      var room = band(top, top + math.max(areaHeight, 1));
      while (room.bottom != null && room.right - room.left < areaWidth - 0.5) {
        final next = nextBottom(top);
        if (next == null || next <= top) break;
        top = next;
        room = band(top, top + math.max(areaHeight, 1));
      }
      final x = side == 'right' ? room.right - areaWidth : room.left;
      final rect = Rect.fromLTWH(x, top, areaWidth, areaHeight);
      final boxOffset = Offset(x + margins.left, top + margins.top);
      floats.add(
        _Placed(
          rect,
          side,
          sized: sized,
          carried: layout
              ? CssCarriedFloat(CssFloatArea(rect, side), child, boxOffset)
              : null,
        ),
      );
      floatTop = math.max(floatTop, top);
      if (layout) {
        setOffset(child, boxOffset);
      } else {
        place?.call(child, boxOffset, constraints);
      }
    }

    // The floats anchored in the text of [child], the boxes after it.
    List<RenderBox> anchoredAfter(RenderBox child) {
      final anchored = <RenderBox>[];
      for (
        var next = childAfter(child);
        next != null;
        next = childAfter(next)
      ) {
        final data = next.parentData! as FloatFlowParentData;
        if (!data.anchored || data.float == null) break;
        anchored.add(next);
      }
      return anchored;
    }

    final placedEarly = <RenderBox>{};
    // Where the first block's first line starts.
    double? firstLine;
    var y = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) {
        // A collapsed margin between the blocks: resolved against the
        // whole width, and a negative one moves the next block up.
        final constraints = BoxConstraints.tightFor(width: width);
        if (layout) {
          child.layout(constraints, parentUsesSize: true);
          setOffset(child, Offset(0, y));
        } else {
          place?.call(child, Offset(0, y), constraints);
        }
        y += child.extentAt(width);
        continue;
      }
      if (placedEarly.contains(child)) continue;
      final data = child.parentData! as FloatFlowParentData;
      if (_floatSide(child) != null) {
        placeFloat(child, y);
        continue;
      }
      y = math.max(y, clearance(data.clear));
      final anchored = anchoredAfter(child);
      placedEarly.addAll(anchored);
      // Measured before it was ever laid out here (no floats set), or for
      // its intrinsic height, a participant is estimated as a block beside
      // the floats.
      final participant = cssFloatParticipantIn(child);
      // Its intrinsic height too, once a layout set its floats: the lines
      // beside them, not the whole block narrowed.
      final usesFloats =
          participant != null &&
          (layout || participant.$1.floatExclusions != null);
      final host = usesFloats && participant.$1 is CssFloatAnchorHost
          ? participant.$1 as CssFloatAnchorHost
          : null;
      if (host == null) {
        // Floats anchored in text that cannot place them: at its top.
        for (final float in anchored) {
          placeFloat(float, y);
        }
      }
      // Measured before this flow first laid it out: its dry height with
      // its lines beside the floats, as the layout will wrap them, when it
      // can tell one.
      if (!usesFloats && participant != null) {
        final dry = _dryHeightBeside(child, participant.$1, width, y, floats);
        if (dry != null) {
          place?.call(
            child,
            Offset(0, y),
            BoxConstraints.tightFor(width: width),
          );
          y += dry;
          continue;
        }
      }
      if (usesFloats) {
        // A block of this formatting context: full width, its lines
        // wrap around the floats.
        final (target, inset, scope) = participant;
        final constraints = BoxConstraints.tightFor(width: width);
        final box = child;
        double layoutTarget() {
          if (!layout) {
            // As laid out with the floats set at the last layout.
            place?.call(box, Offset(0, y), constraints);
            return box.getDryLayout(constraints).height;
          }
          final origin = Offset(0, y) + inset;
          // Only the floats that reach below its top can be beside it.
          final areas = [
            for (final float in floats)
              if (float.rect.bottom > origin.dy + _epsilon)
                CssFloatArea(float.rect, float.side).shift(-origin),
          ];
          join(box, target, areas, scope);
          box.layout(constraints, parentUsesSize: true);
          setOffset(box, Offset(0, y));
          return box.size.height;
        }

        var outer = layoutTarget();
        if (host != null) {
          // Each anchored float is placed on its line as laid out with the
          // floats before it, and the lines from there wrap around it.
          for (var i = 0; i < anchored.length; i++) {
            final anchors = host.floatAnchors;
            final line = i < anchors.length ? anchors[i] : null;
            final at = y + (layout ? _offsetIn(host, child).dy : inset.dy);
            placeFloat(
              anchored[i],
              y,
              anchor: line == null
                  ? null
                  : (
                      top: line.top + at,
                      bottom: line.bottom + at,
                      before: line.before,
                    ),
            );
            if (layout) outer = layoutTarget();
          }
        }
        if (layout) {
          firstLine ??= _offsetIn(target, box).dx + target.firstLineStart;
        }
        // The flow goes on below its last block, also when the box reaches
        // down to its floats.
        final height = outer - target.floatOverhang;
        // The floats placed inside it are floats of this flow.
        final carried = target.carriedFloats;
        if (carried.isNotEmpty) {
          final at = Offset(0, y) + _offsetIn(target, child);
          for (final float in carried) {
            final moved = float.shift(at);
            floats.add(
              _Placed(
                moved.area.rect,
                moved.area.side,
                sized: true,
                carried: moved,
              ),
            );
            floatTop = math.max(floatTop, moved.area.rect.top);
          }
        }
        y += height;
        continue;
      }
      final avoider = _avoiderOf(child);
      var left = 0.0;
      var childWidth = width;
      double height;
      while (true) {
        final room = band(y, y + 1);
        if (room.bottom == null) {
          left = 0;
          childWidth = width;
          height = heightFor(child, width);
          break;
        }
        final beside = math.max(0.0, room.right - room.left);
        final below = room.bottom!;
        // No room, or a block that must not overlap floats and is wider
        // than the space beside them: below the floats.
        if (beside <= 0 ||
            (avoider != null && avoider.requiredWidth(width) > beside + 0.5)) {
          y = nextBottom(y) ?? below;
          continue;
        }
        height = heightFor(child, beside);
        // A browser wraps only the lines beside the floats; a block can't
        // split here, so one that would mostly run on below them starts
        // under them at full width instead of staying narrow to its end.
        if (avoider == null && height > 2 * (below - y)) {
          y = below;
          continue;
        }
        // Next to an auto-sized float, check actual layout in a narrow
        // slot so a short caption can still sit beside it.
        if (!room.sized && beside < math.max(120.0, width * 0.3)) {
          final full = heightFor(child, width);
          if (height > full + 0.5) {
            y = below;
            continue;
          }
          if (layout) height = heightFor(child, beside);
        }
        left = room.left;
        childWidth = beside;
        break;
      }
      if (layout) {
        setOffset(child, Offset(left, y));
        firstLine ??= left;
      } else {
        place?.call(
          child,
          Offset(left, y),
          BoxConstraints.tightFor(width: childWidth),
        );
      }
      y += height;
    }
    // A formatting root holds its floats; those of a participant overhang
    // its last block.
    final root = incoming == null;
    var bottom = y;
    if (root || holdsFloats) {
      for (final float in floats) {
        if (!float.external) bottom = math.max(bottom, float.rect.bottom);
      }
    }
    if (layout) {
      _firstLineStart = firstLine ?? 0;
      _floatOverhang = root ? 0 : math.max(0.0, bottom - math.max(0.0, y));
      _carried = root
          ? const []
          : [
              for (final float in floats)
                if (!float.external && float.carried != null) float.carried!,
            ];
    }
    return math.max(0.0, bottom);
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    size = constraints.constrain(Size(width, _run(width, _Measure.layout)));
    positionedChanged();
  }

  // The children with a paint layer, in painting order: positioned boxes in
  // z-index order, and the blocks that hold some for this flow to paint
  // (also painted with the blocks). Null until painted or hit; whoever knows
  // it knows it of the flows inside too, so it is forgotten upwards.
  List<(int, RenderBox)>? _layers;

  @override
  void positionedChanged() {
    if (_layers == null) return;
    _layers = null;
    super.positionedChanged();
  }

  List<(int, RenderBox)> get _layered => _layers ??= _findLayers();

  List<(int, RenderBox)> _findLayers() {
    List<(int, int, RenderBox)>? found;
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as FloatFlowParentData;
      final participant = data.participant;
      int? layer;
      if (participant != null && identical(participant.painter, this)) {
        data.layer = null;
        if (participant.holdsPositioned) layer = 0;
      } else {
        // A clip keeps the positioned boxes inside it within its box: the
        // box is painted with the blocks, not over the floats beside it. A
        // box in a layer of its own that its floats overhang (`opacity`) is
        // painted after the blocks they reach over.
        layer = data.layer =
            cssPaintLayerOf(
              child,
              deep: participant == null || !participant.holdsFloats,
            ) ??
            (participant != null &&
                    !participant.holdsFloats &&
                    participant.carriedFloats.isNotEmpty
                ? 0
                : null);
      }
      if (layer != null) (found ??= []).add((layer, index, child));
      index++;
    }
    if (found == null) return const [];
    found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
    return [for (final (layer, _, child) in found) (layer, child)];
  }

  @override
  bool get holdsPositioned => _layered.any((entry) => entry.$1 >= 0);

  /// The part of [child] whose floats and positioned boxes this flow
  /// paints, with its offset in this box.
  (CssFloatParticipant, Offset)? _paintedFor(RenderBox child) {
    final data = child.parentData! as FloatFlowParentData;
    final participant = data.participant;
    if (participant == null || !identical(participant.painter, this)) {
      return null;
    }
    return (participant, data.offset + _offsetIn(participant, child));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    return constraints.constrain(Size(width, _run(width, _Measure.dry)));
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) continue;
      widest = math.max(widest, child.getMinIntrinsicWidth(height));
    }
    return widest;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var floats = 0.0;
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) continue;
      if (_floatSide(child) != null) {
        final data = child.parentData! as FloatFlowParentData;
        final fixed = data.float == null ? _floatWidth : data.width;
        floats += fixed ?? child.getMaxIntrinsicWidth(height);
      } else {
        widest = math.max(widest, child.getMaxIntrinsicWidth(height));
      }
    }
    return floats + widest;
  }

  /// A flow of blocks without floats of its own, measured dry with
  /// [floats] beside it: its blocks wrap around them. A flow with floats
  /// of its own is estimated (they would overhang it and carry on into
  /// the flow around it, which a dry run does not report).
  @override
  double? dryHeightBeside(
    BoxConstraints constraints,
    List<CssFloatArea> floats,
  ) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_floatSide(child) != null) return null;
    }
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    return constraints.constrainHeight(
      _run(width, _Measure.dry, exclusions: floats),
    );
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _run(width, _Measure.intrinsic);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _run(width, _Measure.intrinsic);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  // Mirrors computeDistanceToActualBaseline: the first child (in child order,
  // so a leading float first) that has a baseline, at the position the dry
  // run gives it.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    final placements = <(RenderBox, Offset, BoxConstraints)>[];
    _run(
      width,
      _Measure.dry,
      place: (child, offset, childConstraints) =>
          placements.add((child, offset, childConstraints)),
    );
    for (final (child, offset, childConstraints) in placements) {
      if (child is RenderCssMarginGap) continue;
      final result = cssDryBaselineOf(child, childConstraints, baseline);
      if (result != null) return result + offset.dy;
    }
    return null;
  }

  // The blocks of the formatting context, then its floats, then its
  // positioned boxes in their z-index layers (CSS 2.1 Appendix E), those of
  // the flows inside included; the [painter], if any, paints the last two.
  @override
  void paint(PaintingContext context, Offset offset) {
    void paintChild(RenderBox child) => context.paintChild(
      child,
      (child.parentData! as FloatFlowParentData).offset + offset,
    );
    for (final (layer, child) in _layered) {
      if (layer < 0) paintChild(child);
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as FloatFlowParentData;
      if (data.layer == null && _floatSide(child) == null) paintChild(child);
    }
    if (painter != null) return;
    paintFloats(context, offset);
    paintPositioned(context, offset);
  }

  @override
  void paintFloats(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as FloatFlowParentData;
      if (data.layer != null) continue;
      if (_floatSide(child) != null) {
        context.paintChild(child, data.offset + offset);
      } else if (_paintedFor(child) case (final inner, final at)?) {
        inner.paintFloats(context, at + offset);
      }
    }
  }

  @override
  void paintPositioned(PaintingContext context, Offset offset) {
    for (final (layer, child) in _layered) {
      if (layer < 0) continue;
      if (_paintedFor(child) case (final inner, final at)?) {
        inner.paintPositioned(context, at + offset);
      } else {
        final data = child.parentData! as FloatFlowParentData;
        context.paintChild(child, data.offset + offset);
      }
    }
  }

  // A box moved up by a negative margin is still hit where it is drawn.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  // The reverse of the paint order: a float overhanging its block lies over
  // the blocks after it.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (hitTestPositioned(result, position: position) ||
        hitTestFloats(result, position: position)) {
      return true;
    }
    final layered = _layered;
    final scope = RenderHtmlInkOverflowScope.of(this);
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final data = child.parentData! as FloatFlowParentData;
      if (data.layer == null &&
          _floatSide(child) == null &&
          _hitChild(child, result, position, scope)) {
        return true;
      }
    }
    for (final (layer, child) in layered.reversed) {
      if (layer < 0 && _hitLayer(child, result, position, scope)) return true;
    }
    return false;
  }

  @override
  bool hitTestFloats(BoxHitTestResult result, {required Offset position}) {
    final layered = _layered.isNotEmpty;
    RenderHtmlInkOverflowScope? scope;
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final data = child.parentData! as FloatFlowParentData;
      if (layered && data.layer != null) continue;
      if (_floatSide(child) != null) {
        scope ??= RenderHtmlInkOverflowScope.of(this);
        if (_hitChild(child, result, position, scope)) return true;
      } else if (_hitInside(
        child,
        result,
        position,
        (inner, result, local) =>
            inner.carriedFloats.any((float) => float.contains(local)) &&
            inner.hitTestFloats(result, position: local),
      )) {
        return true;
      }
    }
    return false;
  }

  @override
  bool hitTestPositioned(BoxHitTestResult result, {required Offset position}) {
    RenderHtmlInkOverflowScope? scope;
    for (final (layer, child) in _layered.reversed) {
      if (layer < 0) break;
      final data = child.parentData! as FloatFlowParentData;
      if (data.layer == null) {
        if (_hitInside(
          child,
          result,
          position,
          (inner, result, local) =>
              inner.hitTestPositioned(result, position: local),
        )) {
          return true;
        }
      } else {
        scope ??= RenderHtmlInkOverflowScope.of(this);
        if (_hitLayer(child, result, position, scope)) return true;
      }
    }
    return false;
  }

  bool _hitChild(
    RenderBox child,
    BoxHitTestResult result,
    Offset position,
    RenderHtmlInkOverflowScope? scope,
  ) => result.addWithPaintOffset(
    offset: (child.parentData! as FloatFlowParentData).offset,
    position: position,
    hitTest: (result, transformed) =>
        child.hitTest(result, position: transformed) ||
        (scope?.hitTestBlockOverflow(child, result, transformed) ?? false),
  );

  /// Hits what this flow paints of the flow inside [child], by [hitTest].
  bool _hitInside(
    RenderBox child,
    BoxHitTestResult result,
    Offset position,
    bool Function(CssFloatParticipant, BoxHitTestResult, Offset) hitTest,
  ) {
    if (_paintedFor(child) case (final inner, final at)?) {
      final hit = result.addWithPaintOffset(
        offset: at,
        position: position,
        hitTest: (result, local) => hitTest(inner, result, local),
      );
      if (hit) cssAddHitPath(result, inner, this, position);
      return hit;
    }
    return false;
  }

  /// Hits [child], a box in a layer of its own, or the floats that overhang
  /// it: they are drawn with it but lie outside it.
  bool _hitLayer(
    RenderBox child,
    BoxHitTestResult result,
    Offset position,
    RenderHtmlInkOverflowScope? scope,
  ) {
    if (_hitChild(child, result, position, scope)) return true;
    final inner = (child.parentData! as FloatFlowParentData).participant;
    if (inner == null || inner.carriedFloats.isEmpty) return false;
    final hit = result.addWithPaintTransform(
      transform: inner.getTransformTo(this),
      position: position,
      hitTest: (result, local) => inner.hitTestFloats(result, position: local),
    );
    if (hit) cssAddHitPath(result, inner, this, position);
    return hit;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('floatWidth', _floatWidth, ifNull: 'intrinsic'))
      ..add(
        FlagProperty('right', value: _right, ifTrue: 'right', ifFalse: 'left'),
      )
      ..add(
        FlagProperty(
          'participant',
          value: floatExclusions != null,
          ifTrue: 'participant',
          ifFalse: 'formatting root',
        ),
      );
  }
}
