import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../analysis/html_render_report.dart' show HtmlWideContentKind;
import '../../css/html_style.dart';
import '../../widget/html_ink_overflow.dart';
import '../../widget/zoom/drag_handoff.dart';
import '../../widget/zoom/zoom_surface.dart';
import '../builder/float_layout.dart' show FloatColumnResult;
import '../builder/predicates.dart' show resolveAbsoluteLength;
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../link_detector.dart' show stripInvisibleBreaks;
import '../paint/css_box_decoration.dart' show repaintTextBackgroundsAround;
import 'fitting_width.dart';
import 'float_flow.dart' show FloatAvoider;
import 'inline_text_indent.dart' show RenderTextIndent;
import 'percent_boxes.dart' show PercentPadding;
import 'positioned_box.dart' show CssOutlineLayer, CssRelativePosition;
import 'wide_content.dart' show HtmlWideContentSource;

/// `HtmlOverflowStrategy.scrollableBlocks`: [results] (what [element]
/// built to) with each block's border box in a [HtmlBlockScroller] when the
/// element is a candidate. Margins stay outside the scroller, so they
/// collapse as before; floats, column results and inline boxes are left
/// alone.
///
/// The candidates are `<pre>` and elements whose own `white-space` is
/// `pre` or `nowrap`, tables (`<table>`, `display: table`), elements with
/// an authored `overflow-x` (or `overflow`) of `auto` or `scroll`, and
/// elements with a fixed width.
///
/// Under `HtmlOverflowStrategy.adaptive` see [_wrapAdaptiveBlocks].
List<HtmlBuildResult> wrapScrollableBlocks(
  dom.Element element,
  HtmlRenderContext context,
  List<HtmlBuildResult> results,
) {
  if (context.builder.session.adaptiveOverflow) {
    return _wrapAdaptiveBlocks(element, context, results);
  }
  if (!results.any((result) => result is BlockResult)) return results;
  if (!_isCandidate(element, context)) return results;
  final style = context.style;
  final declared = resolveAbsoluteLength(
    style.width,
    style.resolvedFontSize,
    context.config.baseFontSize,
  );
  return [
    for (final result in results)
      result is BlockResult
          ? result.mapBox(
              (box) => HtmlBlockScroller(
                message: context.builder.session.messageEpoch,
                kind: _kindOf(element, style),
                declaredWidth: declared,
                child: box,
              ),
            )
          : result,
  ];
}

/// `HtmlOverflowStrategy.adaptive`: [results] with the boxes that cannot
/// narrow to a phone in a [HtmlBlockScroller]: flex and grid containers,
/// elements the author scrolls and elements with a fixed width (floated
/// ones included). Tables and lines that do not wrap (`<pre>`, `nowrap`)
/// get theirs where they are built.
List<HtmlBuildResult> _wrapAdaptiveBlocks(
  dom.Element element,
  HtmlRenderContext context,
  List<HtmlBuildResult> results,
) {
  final tag = element.localName ?? '';
  final style = context.style;
  if (results.isEmpty ||
      tag == 'img' ||
      tag == 'body' ||
      tag == 'html' ||
      tag == 'table' ||
      style.display == CssDisplay.table) {
    return results;
  }
  final scrolls = _authorScrolls(context);
  final fixed = _fixedWidth(context) > 0;
  if (!scrolls &&
      !fixed &&
      !style.isFlexContainer &&
      !_isGrid(element, context)) {
    return results;
  }
  final empty = fixed && !_showsContent(element, context);
  Widget scroller(Widget box) => switch (box) {
    // Floats look for the avoider among the children of their flow.
    FloatAvoider(:final child?, :final width, :final fraction) => FloatAvoider(
      width: width,
      fraction: fraction,
      child: scroller(child),
    ),
    // A positioned box is painted and hit where its offsets move it, with
    // the absolutely positioned boxes that reach outside it.
    CssRelativePosition(
      :final child?,
      :final offsets,
      :final zIndex,
      :final reference,
    ) =>
      CssRelativePosition(
        offsets: offsets,
        zIndex: zIndex,
        reference: reference,
        child: scroller(child),
      ),
    // Its flow paints a box with an outline after the boxes around it.
    CssOutlineLayer(:final child?) => CssOutlineLayer(child: scroller(child)),
    // A percentage margin is a part of the container's width, not of the
    // width the content needs.
    PercentPadding(:final child?, negativeSides: true) => PercentPadding(
      fractions: box.fractions,
      offsets: box.offsets,
      functions: box.functions,
      negativeSides: true,
      fromContainingBlock: box.fromContainingBlock,
      child: scroller(child),
    ),
    _ => HtmlBlockScroller.adaptive(
      message: context.builder.session.messageEpoch,
      kind: HtmlWideContentKind.block,
      yields: scrolls,
      measures: style.isFlexContainer,
      empty: empty,
      textDirection: style.textDirection,
      child: box,
    ),
  };
  return [
    for (final result in results)
      switch (result) {
        BlockResult() => result.mapBox(scroller),
        FloatColumnResult(floatWidth: _?) => result.withWidget(
          scroller(result.widget),
        ),
        _ => result,
      },
  ];
}

/// Whether [element] is a grid container (laid out as a block).
bool _isGrid(dom.Element element, HtmlRenderContext context) =>
    context.style.display == CssDisplay.block &&
    context.builder.session.owner.displayKeywordFor(element) == 'grid';

/// Whether [element] shows anything to scroll to: an empty spacer with a
/// fixed width (often a no-break space on a background) does not.
bool _showsContent(dom.Element element, HtmlRenderContext context) {
  final facts = context.builder.session.facts.of(element, context.style);
  return facts.hasImage ||
      facts.hasFormControl ||
      facts.hasVisibleText && _hasInk(element);
}

bool _hasInk(dom.Node node) => node is dom.Text
    ? stripInvisibleBreaks(node.data).trim().isNotEmpty
    : node.nodes.any(_hasInk);

/// What the block of [element] is, for `HtmlRenderReport.wideContent`.
HtmlWideContentKind _kindOf(dom.Element element, HtmlStyle style) =>
    element.localName == 'table' || style.display == CssDisplay.table
    ? HtmlWideContentKind.table
    : style.whiteSpace == CssWhiteSpace.pre
    ? HtmlWideContentKind.preformatted
    : HtmlWideContentKind.block;

/// Whether the author made the element of [context] scroll sideways.
bool _authorScrolls(HtmlRenderContext context) {
  final overflow =
      context.authoredValue('overflow-x') ?? context.authoredValue('overflow');
  return overflow != null &&
      (overflow.contains('auto') || overflow.contains('scroll'));
}

/// The fixed width of the element of [context] in px, or 0.
double _fixedWidth(HtmlRenderContext context) =>
    resolveAbsoluteLength(
      context.style.width,
      context.style.resolvedFontSize,
      context.config.baseFontSize,
    ) ??
    0;

bool _isCandidate(dom.Element element, HtmlRenderContext context) {
  final tag = (element.localName ?? '').toLowerCase();
  if (tag == 'img' || tag == 'body' || tag == 'html') return false;
  final style = context.style;
  if (style.float != null) return false;
  if (tag == 'pre' || tag == 'table' || style.display == CssDisplay.table) {
    return true;
  }
  final whiteSpace = context.authoredValue('white-space');
  if (whiteSpace == 'pre' || whiteSpace == 'nowrap') return true;
  return _authorScrolls(context) || _fixedWidth(context) > 0;
}

/// A block box that scrolls horizontally on its own when its content is
/// wider than the space it gets (`HtmlOverflowStrategy.scrollableBlocks` and
/// `HtmlOverflowStrategy.adaptive`).
///
/// It lays [child] out at the larger of the space it gets and the child's
/// min-content width, and counts as zero wide for the min-content width of
/// the boxes around it (so they keep the width they have under `clip`, and
/// the innermost overflowing box scrolls). When the content fits it lays
/// out exactly like [child] alone and takes no pointer events, so a host
/// pager still pages. When it overflows (from the layout that finds it,
/// without another build) it pans with the devices the ambient
/// `ScrollBehavior` drags with, with its physics, and with horizontal
/// wheel and trackpad scrolling, offers screen readers scrolling left and
/// right, and clips the content sideways. Copying the text inside keeps
/// its structure.
class HtmlBlockScroller extends StatefulWidget {
  /// Scrolls [child] horizontally when it overflows.
  const HtmlBlockScroller({
    super.key,
    this.message = 0,
    this.kind = HtmlWideContentKind.block,
    this.declaredWidth,
    required this.child,
  }) : adaptive = false,
       yields = false,
       measures = false,
       empty = false,
       textDirection = null;

  /// Scrolls [child] horizontally when it does not fit although its content
  /// reflowed ([htmlFittingWidth]).
  const HtmlBlockScroller.adaptive({
    super.key,
    this.message = 0,
    required this.kind,
    this.yields = false,
    this.measures = false,
    this.empty = false,
    this.textDirection,
    required this.child,
  }) : adaptive = true,
       declaredWidth = null;

  /// The message the block is part of (`BuildSession.messageEpoch`): in
  /// another one it starts at its start edge again.
  final int message;

  /// The block's declared fixed width (a `<table width>`), which its
  /// content is laid out at when it is wider than the space it gets.
  final double? declaredWidth;

  /// Whether the content reflows before it scrolls: it is laid out at
  /// [htmlFittingWidth] instead of its min-content width.
  final bool adaptive;

  /// What the block is, for `HtmlRenderReport.wideContent`.
  final HtmlWideContentKind kind;

  /// Whether the block scrolls rather than widens a table column that
  /// cannot hold it: a table, preformatted text, a box the author scrolls.
  final bool yields;

  /// Whether the content can need more than its min-content width: a
  /// `table-layout:fixed` table, flex items that do not shrink.
  final bool measures;

  /// Whether the block shows nothing (a spacer with a fixed width): it never
  /// scrolls, and nothing has to make room for it.
  final bool empty;

  /// The block's direction: the content of a right-to-left block starts at
  /// its right edge.
  final TextDirection? textDirection;

  /// The block's border box.
  final Widget child;

  @override
  State<HtmlBlockScroller> createState() => _HtmlBlockScrollerState();
}

class _HtmlBlockScrollerState extends State<HtmlBlockScroller>
    with TickerProviderStateMixin
    implements ScrollContext {
  /// The offset of the viewport before it scrolls.
  final _still = ViewportOffset.zero();

  /// The scroll position, from the layout in which the content first
  /// overflowed on: it drives the viewport, which takes drags, wheel and
  /// trackpad scrolling itself. Blocks that fit never pay for one, and the
  /// tree does not change when one overflows (no `Scrollable` is built
  /// around the content, which cost as much as building the message again
  /// for a message of many wide tables).
  ScrollPosition? _position;

  ScrollBehavior? _behavior;
  ScrollPhysics? _physics;
  double _devicePixelRatio = 1;
  DeviceGestureSettings? _gestureSettings;
  bool _canDrag = false;

  HorizontalDragGestureRecognizer? _drag;
  Drag? _dragging;
  ScrollHoldController? _hold;

  RenderBlockScrollViewport? get _viewport {
    final object = context.findRenderObject();
    return object is RenderBlockScrollViewport ? object : null;
  }

  /// Called during layout when the content overflows: the position the
  /// viewport takes from now on.
  ScrollPosition? _overflowed() {
    final existing = _position;
    if (existing != null) return existing;
    final physics = _physics;
    if (physics == null) return null;
    _follow();
    return _position = _BlockScrollPosition(
      physics: physics,
      context: this,
      onOverscroll: _overscrolledOnce,
    );
  }

  /// The scroll views the block moves in. Flutter does not look into a
  /// semantics node again while its part on screen keeps its size: without
  /// an update the rows of a table higher than the screen would stay shown
  /// or hidden to screen readers as they were before scrolling.
  List<ScrollPosition> _around = const [];

  void _movedAround() => _viewport?.markNeedsSemanticsUpdate();

  void _follow() {
    for (final position in _around) {
      position.addListener(_movedAround);
    }
  }

  void _unfollow() {
    for (final position in _around) {
      position.removeListener(_movedAround);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unfollow();
    _around = [
      for (
        var host = Scrollable.maybeOf(context);
        host != null;
        host = Scrollable.maybeOf(host.context)
      )
        host.position,
    ];
    if (_position != null) _follow();
    final behavior = _behavior = ScrollConfiguration.of(context);
    final physics = behavior.getScrollPhysics(context);
    final old = _position;
    if (old != null && _physics.runtimeType != physics.runtimeType) {
      // As `Scrollable` does: a new position with the new physics takes
      // over from the old one.
      _position = _BlockScrollPosition(
        physics: physics,
        context: this,
        oldPosition: old,
        onOverscroll: _overscrolledOnce,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _physics = physics;
    _devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    _gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    _drag?.dispose();
    _drag = null;
  }

  @override
  void didUpdateWidget(HtmlBlockScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    final position = _position;
    if (widget.message == oldWidget.message || position == null) return;
    // The viewport takes a new position when this message's block overflows.
    _position = null;
    _unfollow();
    _canDrag = false;
    _drag?.dispose();
    _drag = null;
    _dragging = null;
    _hold = null;
    _overscrolled = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => position.dispose());
  }

  /// Keeps the content (its elements and render objects) when the
  /// overscroll indicator is put around it. Scroll notifications start from
  /// its context, below the indicator, which listens for them.
  final _contentKey = GlobalKey();

  /// Whether the content was scrolled past an edge: from then on the
  /// ambient `ScrollBehavior`'s overscroll indicator is built around it.
  bool _overscrolled = false;

  /// Called when the position scrolls past an edge for the first time.
  void _overscrolledOnce() {
    if (_overscrolled || !mounted) return;
    void show() {
      if (mounted && !_overscrolled) setState(() => _overscrolled = true);
    }

    // A ballistic overscroll can come in a frame's callbacks; a drag
    // comes between frames.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => show());
    } else {
      show();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = KeyedSubtree(key: _contentKey, child: widget.child);
    // The ambient `ScrollBehavior`'s overscroll indicator (a stretch or a
    // glow on Android), as a `Scrollable` builds it, from the first time
    // the content is scrolled past an edge (it then reacts from the next
    // pointer move on): a message of many blocks pays nothing for it
    // otherwise, and the content keeps its elements when it is put
    // around it. It sits inside the viewport, around the content, which
    // the viewport scrolls: overscroll only happens at the content's
    // ends, where they meet the viewport's, so the content stretches (or
    // glows) at the viewport's edge.
    final behavior = _behavior;
    if (_overscrolled && behavior != null) {
      content = behavior.buildOverscrollIndicator(
        context,
        content,
        const ScrollableDetails(direction: AxisDirection.right),
      );
    }
    return _BlockScrollViewport(
      offset: _position ?? _still,
      scroller: widget,
      onOverflow: _overflowed,
      onPointer: _pointer,
      child: content,
    );
  }

  // --- Gestures (as `Scrollable` handles them) ---

  void _pointer(PointerEvent event) {
    final position = _position;
    if (position == null) return;
    switch (event) {
      case PointerDownEvent():
        if (_canDrag) _recognizer().addPointer(event);
      case PointerPanZoomStartEvent():
        if (_canDrag) _recognizer().addPointerPanZoom(event);
      case PointerScrollEvent():
        _pointerScroll(event, position);
      case PointerScrollInertiaCancelEvent():
        position.pointerScroll(0);
      default:
    }
  }

  HorizontalDragGestureRecognizer _recognizer() {
    final behavior = _behavior!;
    final physics = _physics;
    return _drag ??=
        HtmlBlockDragRecognizer(
            supportedDevices: behavior.dragDevices,
            shouldHandOff: _shouldHandOff,
          )
          ..onDown = _dragDown
          ..onStart = _dragStart
          ..onUpdate = _dragUpdate
          ..onEnd = _dragEnd
          ..onCancel = _dragCancel
          ..minFlingDistance = physics?.minFlingDistance
          ..minFlingVelocity = physics?.minFlingVelocity
          ..maxFlingVelocity = physics?.maxFlingVelocity
          ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(context)
          ..multitouchDragStrategy = behavior.getMultitouchDragStrategy(context)
          ..dragStartBehavior = DragStartBehavior.start
          ..gestureSettings = _gestureSettings;
  }

  bool _shouldHandOff(double dx) {
    final position = _position;
    if (position == null || htmlCanDragScroll(position, dx)) return false;
    if (HtmlZoomSurfaceScope.maybeOf(context)?.canPan(dx) ?? false) return true;
    final host = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
    return host != null && htmlCanDragScroll(host, dx);
  }

  void _dragDown(DragDownDetails details) {
    _hold = _position?.hold(() => _hold = null);
  }

  void _dragStart(DragStartDetails details) {
    _dragging = _position?.drag(details, () => _dragging = null);
  }

  void _dragUpdate(DragUpdateDetails details) => _dragging?.update(details);

  void _dragEnd(DragEndDetails details) => _dragging?.end(details);

  void _dragCancel() {
    _hold?.cancel();
    _dragging?.cancel();
  }

  void _pointerScroll(PointerScrollEvent event, ScrollPosition position) {
    if (HardwareKeyboard.instance.isControlPressed &&
        (HtmlZoomSurfaceScope.maybeOf(context)?.wheelZoom ?? false)) {
      return;
    }
    final behavior = _behavior;
    final physics = _physics;
    if (behavior == null ||
        physics == null ||
        !physics.shouldAcceptUserOffset(position)) {
      return;
    }
    // A mouse wheel turned with a modifier (shift) scrolls sideways.
    final flip =
        event.kind == PointerDeviceKind.mouse &&
        HardwareKeyboard.instance.logicalKeysPressed.any(
          behavior.pointerAxisModifiers.contains,
        );
    final delta = flip ? event.scrollDelta.dy : event.scrollDelta.dx;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (delta == 0 || target == position.pixels) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final position = _position;
      if (position == null || event is! PointerScrollEvent) return;
      position.pointerScroll(
        flip ? event.scrollDelta.dy : event.scrollDelta.dx,
      );
    });
  }

  // --- ScrollContext ---

  @override
  BuildContext? get notificationContext {
    if (!mounted) return null;
    return _contentKey.currentContext ?? context;
  }

  @override
  BuildContext get storageContext => context;

  @override
  TickerProvider get vsync => this;

  @override
  AxisDirection get axisDirection => AxisDirection.right;

  @override
  double get devicePixelRatio => _devicePixelRatio;

  @override
  void setIgnorePointer(bool value) {}

  @override
  void setCanDrag(bool value) {
    if (value == _canDrag) return;
    _canDrag = value;
    if (!value) _dragCancel();
  }

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) =>
      _viewport?.markNeedsSemanticsUpdate();

  @override
  void saveOffset(double offset) {}

  @override
  void dispose() {
    _unfollow();
    _drag?.dispose();
    _position?.dispose();
    _still.dispose();
    super.dispose();
  }
}

/// The scroll position of a [HtmlBlockScroller], which reports the first
/// time it scrolls past an edge ([onOverscroll]). It stays out of the
/// [PageStorage]: the offset there is that of the host's scroll view around
/// the message.
class _BlockScrollPosition extends ScrollPositionWithSingleContext {
  _BlockScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.onOverscroll,
  }) : super(keepScrollOffset: false, debugLabel: 'HtmlBlockScroller');

  final VoidCallback onOverscroll;

  @override
  void didOverscrollBy(double value) {
    onOverscroll();
    super.didOverscrollBy(value);
  }
}

/// Whether a block scroller found in the last layout that its content
/// overflows and cannot scroll before the next frame: a reveal or a find
/// made now would not scroll it yet. A scroller takes its scroll position
/// in the layout that finds the overflow, so this is always false.
/// Internal.
bool get htmlBlockScrollersUpgrading => false;

class _BlockScrollViewport extends SingleChildRenderObjectWidget {
  const _BlockScrollViewport({
    required this.offset,
    required this.scroller,
    required this.onOverflow,
    required this.onPointer,
    super.child,
  });

  final ViewportOffset offset;
  final HtmlBlockScroller scroller;
  final ScrollPosition? Function() onOverflow;
  final void Function(PointerEvent event) onPointer;

  @override
  RenderBlockScrollViewport createRenderObject(BuildContext context) =>
      _configured(RenderBlockScrollViewport(offset));

  RenderBlockScrollViewport _configured(RenderBlockScrollViewport viewport) =>
      viewport
        ..declaredWidth = scroller.declaredWidth
        ..adaptive = scroller.adaptive
        ..kind = scroller.kind
        ..yields = scroller.yields
        ..measures = scroller.measures
        ..empty = scroller.empty
        ..startsAtRight = scroller.textDirection == TextDirection.rtl
        ..onOverflow = onOverflow
        ..onPointer = onPointer;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderBlockScrollViewport renderObject,
  ) => _configured(renderObject..offset = offset);
}

/// The viewport of a [HtmlBlockScroller]. Internal.
class RenderBlockScrollViewport extends RenderBox
    with RenderObjectWithChildMixin<RenderBox>, HtmlAdaptiveBox
    implements
        RenderAbstractViewport,
        HtmlFittingWidth,
        HtmlInkOverflow,
        HtmlWideContentSource {
  RenderBlockScrollViewport(this._offset);

  ViewportOffset _offset;

  /// The scroll position.
  ViewportOffset get offset => _offset;
  set offset(ViewportOffset value) {
    if (identical(value, _offset)) return;
    if (attached) _offset.removeListener(_scrolled);
    _offset = value;
    if (attached) _offset.addListener(_scrolled);
    markNeedsLayout();
  }

  void _scrolled() {
    markNeedsPaint();
    repaintTextBackgroundsAround(this);
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(_scrolled);
  }

  @override
  void detach() {
    _offset.removeListener(_scrolled);
    if (_registered) adaptiveScope?.unregister(this);
    _registered = false;
    super.detach();
  }

  /// Called (during layout) when the content is wider than the box: the
  /// scroll position the box takes from then on, if any.
  ScrollPosition? Function()? onOverflow;

  /// Receives the pointer events on the box while it scrolls (drags, wheel
  /// and trackpad scrolling).
  void Function(PointerEvent event)? onPointer;

  @override
  bool hitTestSelf(Offset position) =>
      overflows && onPointer != null && _offset is ScrollPosition;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent ||
        event is PointerSignalEvent ||
        event is PointerPanZoomStartEvent) {
      onPointer?.call(event);
    }
  }

  double? _declaredWidth;

  /// The block's declared fixed width, if any.
  double? get declaredWidth => _declaredWidth;
  set declaredWidth(double? value) {
    if (value == _declaredWidth) return;
    _declaredWidth = value;
    markNeedsLayout();
  }

  bool _adaptive = false;

  /// See [HtmlBlockScroller.adaptive].
  @override
  bool get adaptive => _adaptive;
  set adaptive(bool value) {
    if (value == _adaptive) return;
    _adaptive = value;
    markNeedsLayout();
  }

  @override
  bool get givesUpWidth => false;

  bool _yields = false;

  /// See [HtmlBlockScroller.yields].
  bool get yields => _yields;
  set yields(bool value) {
    if (value == _yields) return;
    _yields = value;
    markNeedsLayout();
  }

  bool _measures = false;

  /// See [HtmlBlockScroller.measures].
  bool get measures => _measures;
  set measures(bool value) {
    if (value == _measures) return;
    _measures = value;
    markNeedsLayout();
  }

  bool _empty = false;

  /// See [HtmlBlockScroller.empty].
  bool get empty => _empty;
  set empty(bool value) {
    if (value == _empty) return;
    _empty = value;
    markNeedsLayout();
  }

  /// See [HtmlBlockScroller.kind].
  HtmlWideContentKind kind = HtmlWideContentKind.block;

  bool _startsAtRight = false;

  /// Whether the content starts at its right edge (right-to-left text).
  bool get startsAtRight => _startsAtRight;
  set startsAtRight(bool value) {
    if (value == _startsAtRight) return;
    _startsAtRight = value;
    markNeedsLayout();
  }

  /// The width the content needs in [available] px: its min-content width
  /// or its declared fixed width, whichever is larger; with [adaptive] what
  /// it needs after it reflowed.
  double _neededWidth(double available) {
    final child = this.child!;
    final minContent = child.getMinIntrinsicWidth(double.infinity);
    if (_adaptive) {
      if (_empty) return math.min(minContent, available);
      return minContent <= available && !_measures
          ? minContent
          : htmlFittingWidth(child, available);
    }
    final declared = _declaredWidth;
    return declared != null && declared > minContent ? declared : minContent;
  }

  /// The least width a scroller keeps in a box that cannot hold its
  /// content: enough to read and pan it.
  static const double _leastExtent = 160;

  /// What the boxes around the scroller have to give it: all its content
  /// needs, but not more than [_leastExtent] when it [yields] or does not
  /// fit [available] anyway.
  @override
  double fittingWidth(double available) {
    final child = this.child;
    if (child == null) return 0;
    final own = child.getMinIntrinsicWidth(double.infinity);
    if (!_adaptive) return own;
    if (_empty) return 0;
    final needed = _yields ? own : _neededWidth(available);
    return _yields || needed > available
        ? math.min(needed, _leastExtent)
        : needed;
  }

  /// How far a line of the content starts before the box, towards its start
  /// edge: the marker of a Word list item, which a negative `text-indent`
  /// puts into the margin. It is shown and hit there.
  double _overhang = 0;

  double _overhangOf(RenderObject? node) {
    if (kind == HtmlWideContentKind.table) return 0;
    for (var depth = 0; node != null && depth < 12; depth++) {
      if (node is RenderTextIndent) return node.overhang;
      node = switch (node) {
        RenderObjectWithChildMixin(:final child) => child,
        _ => null,
      };
    }
    return 0;
  }

  double _maxScrollExtent = 0;

  /// Whether the box has scrolled in any layout: it then keeps its semantics
  /// node. Flutter does not take back a semantics boundary that was marked
  /// for an update before the view found that it does not scroll
  /// ([isCutIn]).
  bool _hasScrolled = false;

  /// Whether the content is wider than the box and scrolls.
  bool get overflows => _maxScrollExtent > 0;

  double get _pixels => _offset.hasPixels ? _offset.pixels : 0;

  /// How much wider than the box the content is.
  double _excess = 0;

  /// The width the view shows of the content from its start edge on
  /// ([isCutIn]); 0 from the layout of the box to that of the message.
  double _shown = 0;

  /// Whether the view shows the wide content whole past the box's edge (a
  /// table a little wider than its centred wrapper on a tablet): with
  /// [adaptive] it then stays as [HtmlOverflowStrategy.clip] shows it.
  bool get _spills =>
      _adaptive && _excess > 0 && size.width + _excess <= _shown + 0.01;

  /// Whether the scope knows the content is wider than the box.
  bool _registered = false;

  Offset get _paintOffset => Offset(
    overflows
        ? -_pixels
        : _spills && _startsAtRight
        ? -_excess
        : 0,
    0,
  );

  @override
  Rect? get inkOverflowRect => _spills ? _paintOffset & child!.size : null;

  @override
  HtmlWideContentKind get wideContentKind => kind;

  @override
  Rect? get wideContentRect =>
      overflows ? _paintOffset & Size(size.width + _excess, size.height) : null;

  @override
  bool isCutIn(RenderBox view) {
    if (_excess <= 0) return false;
    final spilled = _spills;
    _shown = htmlShownWidth(this, view, fromRight: _startsAtRight);
    if (_spills != spilled) {
      _applyExtent();
      markNeedsPaint();
      markNeedsSemanticsUpdate();
    }
    return !_spills;
  }

  @override
  bool get scrollsContent => overflows;

  /// Finds out how far the content scrolls. The scroll position hears of it
  /// when the whole message is laid out: a layout in which the content fits
  /// for a moment, before the table around it narrows, neither moves it nor
  /// ends a drag.
  void _applyExtent() {
    _maxScrollExtent = _spills ? 0 : _excess;
    final scope = _adaptive ? adaptiveScope : null;
    if (scope == null) {
      settle();
      return;
    }
    scope.settle(this);
    if (_excess <= 0 && !_registered) return;
    _registered = _excess > 0;
    if (_registered) {
      scope.registerWideBox(this);
    } else {
      scope.unregisterWideBox(this);
    }
    if (_spills) {
      scope.registerBlockOverflow(this);
    } else {
      scope.unregister(this);
    }
  }

  /// The extent the scroll position has.
  double _settledExtent = 0;

  @override
  void settle() {
    var previousExtent = _settledExtent;
    _settledExtent = _maxScrollExtent;
    if (_maxScrollExtent > 0) {
      _hasScrolled = true;
      // The box scrolls from this layout on: its position takes over.
      final position = onOverflow?.call();
      if (position != null && !identical(position, _offset)) {
        if (attached) _offset.removeListener(_scrolled);
        _offset = position;
        if (attached) _offset.addListener(_scrolled);
        previousExtent = 0;
      }
      // Right-to-left content starts at its right edge, and what the reader
      // sees stays at its distance from there when the width changes.
      if (_startsAtRight && _maxScrollExtent != previousExtent) {
        _offset.correctBy(
          math.max(_maxScrollExtent - previousExtent, -_pixels),
        );
      }
    }
    // Content that needs less scrolling than before (a wider view) stays at
    // its end at most, without an animation.
    if (_pixels > _maxScrollExtent) {
      _offset.correctBy(_maxScrollExtent - _pixels);
    }
    _offset.applyViewportDimension(size.width);
    _offset.applyContentDimensions(0, _maxScrollExtent);
    if (previousExtent != _maxScrollExtent) markNeedsSemanticsUpdate();
  }

  /// The width the child is laid out at for [constraints]: the space it
  /// gets, or the width its content needs when that is wider.
  BoxConstraints _childConstraints(BoxConstraints constraints) {
    if (!constraints.hasBoundedWidth) return constraints;
    final available = constraints.maxWidth;
    final needed = _neededWidth(available);
    if (needed <= available + 0.01) return constraints;
    return constraints.copyWith(
      minWidth: math.min(constraints.minWidth, needed),
      maxWidth: needed,
    );
  }

  Size _sizeFor(BoxConstraints constraints, Size childSize) {
    final width = constraints.hasBoundedWidth
        ? math.min(childSize.width, constraints.maxWidth)
        : childSize.width;
    return constraints.constrain(Size(width, childSize.height));
  }

  // The boxes around see the content's own min-content width, so they size
  // (an auto table sharing out its columns, a float, a flex item) exactly
  // as under clip; only a box that still gets less than that scrolls.
  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  double _contentWidthFor(double width) {
    if (!width.isFinite) return width;
    return math.max(width, _neededWidth(width));
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final child = this.child;
    return child == null
        ? 0
        : child.getMinIntrinsicHeight(_contentWidthFor(width));
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final child = this.child;
    return child == null
        ? 0
        : child.getMaxIntrinsicHeight(_contentWidthFor(width));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(
      constraints,
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      _excess = 0;
    } else {
      child.layout(_childConstraints(constraints), parentUsesSize: true);
      size = _sizeFor(constraints, child.size);
      _overhang = _overhangOf(child);
      _excess = math.max(0, child.size.width - size.width);
    }
    _shown = 0;
    _applyExtent();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    if ((inkOverflowRect?.contains(position) == true ||
            _overhangRect.contains(position)) &&
        hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (!overflows) {
      _clip.layer = null;
      context.paintChild(child, offset + _paintOffset);
      return;
    }
    // Clipped sideways only: ink above and below the box still shows.
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      _clipRect,
      (context, offset) => context.paintChild(child, offset + _paintOffset),
      oldLayer: _clip.layer,
    );
  }

  Rect get _clipRect => Rect.fromLTRB(
    _startsAtRight ? 0 : -_overhang,
    -size.height,
    size.width + (_startsAtRight ? _overhang : 0),
    size.height * 2,
  );

  /// The box with the [_overhang] beside it.
  Rect get _overhangRect => _startsAtRight
      ? Rect.fromLTRB(0, 0, size.width + _overhang, size.height)
      : Rect.fromLTRB(-_overhang, 0, size.width, size.height);

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(_paintOffset.dx, 0, 0, 1);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject? child) =>
      overflows ? _clipRect : null;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    if (overflows && !_clipRect.contains(position)) return false;
    return result.addWithPaintOffset(
      offset: _paintOffset,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    rect ??= target.paintBounds;
    final child = this.child;
    if (target is! RenderBox || child == null) {
      return RevealedOffset(offset: _pixels, rect: rect);
    }
    final bounds = MatrixUtils.transformRect(
      target.getTransformTo(child),
      rect,
    );
    final offset = bounds.left - (size.width - bounds.width) * alignment;
    return RevealedOffset(
      offset: offset,
      rect: bounds.shift(Offset(-offset, 0)),
    );
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (!overflows || !_offset.allowImplicitScrolling) {
      super.showOnScreen(
        descendant: descendant,
        rect: rect,
        duration: duration,
        curve: curve,
      );
      return;
    }
    final shown = RenderViewportBase.showInViewport(
      descendant: descendant,
      viewport: this,
      offset: _offset,
      rect: rect,
      duration: duration,
      curve: curve,
    );
    super.showOnScreen(rect: shown, duration: duration, curve: curve);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // A block that fits again (a rotation) keeps its node, see [_hasScrolled].
    config
      ..isSemanticBoundary = _hasScrolled
      ..explicitChildNodes = _hasScrolled;
    final position = _offset;
    if (!overflows || position is! ScrollPosition || !position.haveDimensions) {
      return;
    }
    // As a `Scrollable`: a node around those of the content that scrolls
    // left and right a page at a time.
    config
      ..hasImplicitScrolling = true
      ..scrollPosition = position.pixels
      ..scrollExtentMin = position.minScrollExtent
      ..scrollExtentMax = position.maxScrollExtent;
    final page = size.width * 0.8;
    if (position.pixels < position.maxScrollExtent) {
      config.onScrollLeft = () => position.animateTo(
        math.min(position.maxScrollExtent, position.pixels + page),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
    if (position.pixels > position.minScrollExtent) {
      config.onScrollRight = () => position.animateTo(
        math.max(position.minScrollExtent, position.pixels - page),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
  }

  /// The content scrolled out sideways is kept for screen readers. Above and
  /// below, the scroll view around the message decides what is ([_clipAround]).
  @override
  Rect? describeSemanticsClip(RenderObject child) {
    if (!overflows) return null;
    final remaining = _maxScrollExtent - _pixels;
    final bounds = _overhangRect.expandToInclude(semanticBounds);
    final around = _clipAround;
    return Rect.fromLTRB(
      bounds.left - _pixels,
      math.max(bounds.top, around?.top ?? bounds.top),
      bounds.right + remaining,
      math.min(bounds.bottom, around?.bottom ?? bounds.bottom),
    );
  }

  /// The semantics clip the box is in, which [describeSemanticsClip] would
  /// replace, in the box's coordinates.
  Rect? get _clipAround {
    RenderObject node = this;
    for (var parent = node.parent; parent != null; parent = node.parent) {
      if (parent.describeSemanticsClip(node) case final clip?) {
        final transform = getTransformTo(parent);
        // Nothing shows a chunk that is only kept alive.
        return transform.isZero()
            ? Rect.zero
            : MatrixUtils.inverseTransformRect(transform, clip);
      }
      node = parent;
    }
    return null;
  }
}
