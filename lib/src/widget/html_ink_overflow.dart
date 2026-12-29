import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../rendering/layout/positioned_box.dart' show RenderCssAbsoluteLayer;

/// A render box whose ink (the padding, border and background of its inline
/// boxes) may extend outside its bounds. Internal.
@internal
abstract interface class HtmlInkOverflow implements RenderBox {
  /// The rectangle its ink covers, in its own coordinates, when part of it
  /// lies outside its bounds; null when all of it lies inside.
  Rect? get inkOverflowRect;
}

/// A box of a message laid out under `HtmlOverflowStrategy.adaptive` that
/// may be wider than the space it has, or gives up width when the message
/// does not fit the view ([RenderHtmlInkOverflowScope.narrowsFor]).
/// Internal.
@internal
mixin HtmlAdaptiveBox on RenderBox {
  /// Whether `HtmlOverflowStrategy.adaptive` lays the box out.
  bool get adaptive;

  /// Whether the box itself gives up width (a table, a flex container)
  /// rather than scrolls what is left.
  bool get givesUpWidth => adaptive;

  /// Called after each layout of the message in [view], when every box has
  /// its place: whether the view, or a neighbour, cuts off a box that was
  /// registered as wide.
  bool isCutIn(RenderBox view) => false;

  /// Called at the end of each layout of the message in which the box asked
  /// for it ([RenderHtmlInkOverflowScope.settle]), when it is known what
  /// scrolls.
  void settle() {}

  /// What the box scrolls all of: [htmlShownWidth] of the boxes in it does
  /// not depend on how far it is scrolled.
  bool get scrollsContent => false;

  RenderHtmlInkOverflowScope? _adaptiveScope;

  /// The scope of the message around the box; null outside a view.
  RenderHtmlInkOverflowScope? get adaptiveScope =>
      _adaptiveScope ??= RenderHtmlInkOverflowScope.of(this);

  HtmlAdaptiveBox? _outermost;

  /// The outermost box around this one that gives up width, or the box
  /// itself: they narrow together.
  HtmlAdaptiveBox get _narrowingRoot {
    if (_outermost case final known?) return known;
    HtmlAdaptiveBox root = this;
    final scope = adaptiveScope;
    for (
      var node = parent;
      node != null && !identical(node, scope);
      node = node.parent
    ) {
      if (node is HtmlAdaptiveBox && node.givesUpWidth) root = node;
    }
    return _outermost = root;
  }

  /// Notes that [scope] holds this box, which leaves it in [detach]: a box
  /// may be [_narrowingRoot] of another one and never ask for its scope.
  void _heldBy(RenderHtmlInkOverflowScope scope) => _adaptiveScope ??= scope;

  /// Whether the box, which needs [needed] px, gives up width; always
  /// outside a view.
  bool narrowsFor(double needed) =>
      adaptiveScope?.narrowsFor(this, needed) ?? true;

  @override
  void detach() {
    _adaptiveScope?.removeBox(this);
    _adaptiveScope = null;
    _outermost = null;
    super.detach();
  }
}

/// The ink overflow of the message's inline boxes (links and padded spans)
/// at the view's top and bottom edges. Internal: the outermost widget of
/// `HtmlEmailView` when it neither scrolls horizontally nor zooms.
///
/// The layout size of the view does not change. Inline boxes whose ink
/// extends outside their own bounds register here
/// ([RenderHtmlInkOverflowScope.register]); [HtmlInkOverflowClip] extends
/// the view's clip vertically by them, so they are drawn as Chrome draws
/// them, and a position in that strip that the view's parent offers to the
/// view reaches the link drawn there.
///
/// Flutter routes a pointer only through render boxes whose bounds contain
/// it, so the strip is tappable only when the view's parent is larger
/// there (a `Padding`, a `Column`, a scroll view with spare viewport). A
/// host that sizes the view tightly never offers those positions.
///
/// Under `HtmlOverflowStrategy.adaptive` the scope also decides which of its
/// tables and flex containers ([HtmlAdaptiveBox]) give up width.
@internal
class HtmlInkOverflowScope extends SingleChildRenderObjectWidget {
  /// Creates a scope around [child].
  const HtmlInkOverflowScope({super.key, super.child});

  @override
  RenderHtmlInkOverflowScope createRenderObject(BuildContext context) =>
      RenderHtmlInkOverflowScope();
}

/// Scopes block overflow hit testing inside a transformed viewport.
@internal
class HtmlBlockOverflowScope extends SingleChildRenderObjectWidget {
  const HtmlBlockOverflowScope({super.key, super.child});

  @override
  RenderHtmlInkOverflowScope createRenderObject(BuildContext context) =>
      RenderHtmlInkOverflowScope(extendsInk: false);
}

/// The render object of [HtmlInkOverflowScope]. Internal.
@internal
class RenderHtmlInkOverflowScope extends RenderProxyBox {
  RenderHtmlInkOverflowScope({this._extendsInk = true});

  final bool _extendsInk;
  final _sources =
      <HtmlInkOverflow, bool Function(BoxHitTestResult, Offset)?>{};
  final _blockSources = <HtmlInkOverflow>{};
  final _wideBoxes = <HtmlAdaptiveBox>{};
  final _clips = <RenderHtmlInkOverflowClip>{};

  /// The nearest scope above [node], or null.
  static RenderHtmlInkOverflowScope? of(RenderObject node) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (parent is RenderHtmlInkOverflowScope) return parent;
    }
    return null;
  }

  /// The registered boxes (for tests).
  @visibleForTesting
  Iterable<HtmlInkOverflow> get debugSources => _sources.keys;

  /// Registers [source], whose ink extends outside its bounds, unless an
  /// overflow clip of the message (any clip between it and this scope other
  /// than the view's [HtmlInkOverflowClip]) cuts that ink anyway.
  void register(
    HtmlInkOverflow source, {
    bool Function(BoxHitTestResult, Offset)? hitTestInk,
  }) {
    if (!_extendsInk) return;
    if (_clippedBelow(source)) {
      unregister(source);
      return;
    }
    final wasRegistered = _sources.containsKey(source);
    _sources[source] = hitTestInk;
    if (!wasRegistered) _changed();
  }

  /// Unregisters [source].
  void unregister(HtmlInkOverflow source) {
    _blockSources.remove(source);
    if (!_sources.containsKey(source)) return;
    _sources.remove(source);
    _changed();
  }

  /// Registers horizontal block overflow for hit testing in flow paint order.
  void registerBlockOverflow(HtmlInkOverflow source) {
    if (_clippedBelow(source)) {
      _blockSources.remove(source);
    } else {
      _blockSources.add(source);
    }
  }

  // A table is laid out like under `HtmlOverflowStrategy.clip` first, where
  // it may be wider than its container (a narrower wrapper) and still show
  // whole. Only when the view cuts it, or a box in it, off does it give up
  // width. Each layout of the message finds that out anew: what an earlier
  // one showed (at another width or text scale) does not count. The
  // outermost tables are independent of each other, so a message split into
  // chunks is laid out like the whole one.
  final _narrowed = <HtmlAdaptiveBox>{};

  /// The outermost boxes in which a box kept its width when it was laid out,
  /// with the largest such width, and those that started to narrow after that
  /// in this layout.
  final _kept = <HtmlAdaptiveBox, double>{};
  final _stale = <HtmlAdaptiveBox>{};

  /// Whether [box], which needs [needed] px, gives up width so that the
  /// message fits the view.
  bool narrowsFor(HtmlAdaptiveBox box, double needed) {
    final root = box._narrowingRoot;
    if (_narrowed.contains(root)) return true;
    root._heldBy(this);
    if (needed <= constraints.maxWidth + 0.01) {
      _kept[root] = math.max(needed, _kept[root] ?? 0);
      return false;
    }
    // Wider than the view: it is cut off wherever it lies.
    _narrowed.add(root);
    if (_kept.remove(root) != null) _stale.add(root);
    return true;
  }

  /// [box] is wider than the space it has.
  void registerWideBox(HtmlAdaptiveBox box) => _wideBoxes.add(box);

  /// [box] fits.
  void unregisterWideBox(HtmlAdaptiveBox box) => _wideBoxes.remove(box);

  /// [box] left the message.
  void removeBox(HtmlAdaptiveBox box) {
    for (final boxes in [_wideBoxes, _narrowed, _stale, _unsettled]) {
      boxes.remove(box);
    }
    _kept.remove(box);
  }

  /// The boxes in the message that measure their content at the width of their
  /// last layout, each with what makes it forget that width: a layout of the
  /// message starts without it, like the first one.
  final measuredAtLastWidth = <RenderBox, VoidCallback>{};

  bool _layingOut = false;
  final _unsettled = <HtmlAdaptiveBox>{};

  /// Calls [HtmlAdaptiveBox.settle] of [box] at the end of this layout.
  ///
  /// When a box of a fixed height keeps a change in it from this scope, only
  /// what is in that box is laid out: the next frame lays out the message.
  void settle(HtmlAdaptiveBox box) {
    if (_layingOut) {
      _unsettled.add(box);
      return;
    }
    box.settle();
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      if (attached && identical(box._adaptiveScope, this)) _markAround(box);
    });
  }

  /// Identifies the last layout of the message, among those of every scope:
  /// for what is read from the laid-out boxes once per layout.
  int get layoutGeneration => _layoutGeneration;
  int _layoutGeneration = 0;
  static int _layouts = 0;

  @override
  void performLayout() {
    _layingOut = true;
    if (measuredAtLastWidth.isNotEmpty) {
      invokeLayoutCallback<BoxConstraints>((_) {
        for (final MapEntry(key: box, value: forget)
            in measuredAtLastWidth.entries) {
          forget();
          _markAround(box);
        }
      });
    }
    final width = constraints.maxWidth + 0.01;
    _narrowed.addAll(_kept.keys.where((root) => _kept[root]! > width));
    if (_narrowed.isNotEmpty || _wideBoxes.isNotEmpty) {
      _relayout(_narrowed, around: _wideBoxes);
      _narrowed.forEach(_kept.remove);
      _narrowed.clear();
    }
    _layoutGeneration = ++_layouts;
    _stale.clear();
    super.performLayout();
    final changed = {..._stale};
    for (final box in _findCutBoxes()) {
      for (final root in _narrowingRootsOf(box)) {
        root._heldBy(this);
        if (_narrowed.add(root)) changed.add(root);
      }
    }
    if (changed.isNotEmpty) {
      _relayout(changed);
      super.performLayout();
      _findCutBoxes();
    }
    if (_unsettled.isNotEmpty) {
      invokeLayoutCallback<BoxConstraints>((_) {
        for (final box in _unsettled) {
          box.settle();
        }
      });
      _unsettled.clear();
    }
    _layingOut = false;
  }

  /// The outermost boxes that give up width around [box], or in it.
  static List<HtmlAdaptiveBox> _narrowingRootsOf(HtmlAdaptiveBox box) {
    final root = box._narrowingRoot;
    if (root.givesUpWidth) return [root];
    final roots = <HtmlAdaptiveBox>[];
    void visit(RenderObject node) {
      if (node is HtmlAdaptiveBox && node.givesUpWidth) {
        roots.add(node);
      } else {
        node.visitChildren(visit);
      }
    }

    box.visitChildren(visit);
    return roots;
  }

  List<HtmlAdaptiveBox> _findCutBoxes() {
    final cut = <HtmlAdaptiveBox>[];
    if (_wideBoxes.isEmpty) return cut;
    // A box that scrolls shows all of the boxes in it: from the outside in.
    final boxes = _wideBoxes.toList()
      ..sort((a, b) => a.depth.compareTo(b.depth));
    // The boxes look at those between them and the scope.
    invokeLayoutCallback<BoxConstraints>((_) {
      for (final box in boxes) {
        if (box.isCutIn(this)) cut.add(box);
      }
    });
    _contents.clear();
    return cut;
  }

  /// The boxes and words in each box that [htmlShownWidth] looked at, while
  /// [_findCutBoxes] runs.
  final _contents = <RenderObject, _Contents>{};

  /// Lays the boxes under [roots] that depend on [narrowsFor] out again,
  /// with every box between them, or one of [around], and this one: a
  /// relayout boundary there (a box of a fixed height) would put them off
  /// until this scope has laid out and looked at them.
  void _relayout(
    Iterable<HtmlAdaptiveBox> roots, {
    Iterable<HtmlAdaptiveBox> around = const [],
  }) {
    bool visit(RenderObject node) {
      var depends = node is HtmlAdaptiveBox && node.adaptive;
      node.visitChildren((child) => depends = visit(child) || depends);
      if (depends) node.markNeedsLayout();
      return depends;
    }

    invokeLayoutCallback<BoxConstraints>((_) {
      final marked = <RenderObject>{};
      roots.forEach(visit);
      for (final box in roots.followedBy(around)) {
        _markAround(box, marked);
      }
    });
  }

  /// Marks every box from [box]'s parent up to this one for layout, as far as
  /// they are not in [marked].
  void _markAround(RenderObject box, [Set<RenderObject>? marked]) {
    for (var node = box.parent; node != null; node = node.parent) {
      if (marked != null && !marked.add(node)) return;
      node.markNeedsLayout();
      if (identical(node, this)) return;
    }
  }

  /// Reaches overflow inside [child] after its normal hit test misses, before
  /// the flow tests the next box behind it.
  bool hitTestBlockOverflow(
    RenderBox child,
    BoxHitTestResult result,
    Offset position,
  ) {
    if (_blockSources.isEmpty) return false;
    return result.addWithRawTransform(
      transform: PointerEvent.removePerspectiveTransform(
        child.getTransformTo(this),
      ),
      position: position,
      hitTest: (result, local) =>
          _hitUnreachable(result, local, subtree: child),
    );
  }

  bool _clippedBelow(RenderObject source) {
    for (var node = source.parent; node != null; node = node.parent) {
      if (identical(node, this)) return false;
      if (node is RenderHtmlInkOverflowClip) continue;
      if (node is RenderClipRect ||
          node is RenderClipRRect ||
          node is RenderClipOval ||
          node is RenderClipPath) {
        return true;
      }
    }
    return true;
  }

  void _changed() {
    for (final clip in _clips) {
      clip.markNeedsPaint();
    }
  }

  /// The vertical extent of the registered ink in [target]'s coordinates
  /// (a box between this scope and the sources): the union of their ink
  /// rectangles below [target], or null when there is none.
  Rect? inkBoundsIn(RenderObject target) {
    Rect? bounds;
    for (final source in _sources.keys) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached || !_isBelow(source, target)) {
        continue;
      }
      final mapped = MatrixUtils.transformRect(
        source.getTransformTo(target),
        rect,
      );
      bounds = bounds == null ? mapped : bounds.expandToInclude(mapped);
    }
    return bounds;
  }

  static bool _isBelow(RenderObject node, RenderObject ancestor) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (identical(parent, ancestor)) return true;
    }
    return false;
  }

  /// Tries ink outside this box after a neighbouring chunk's ordinary hit.
  bool hitTestOverflow(BoxHitTestResult result, Offset position) {
    if (position.dx < 0 || position.dx >= size.width) return false;
    if (size.contains(position)) return false;
    return _hitUnreachable(result, position, includeTapBands: true);
  }

  /// Hits a block that shows past its box (a long link in a narrow box)
  /// where the boxes around it do not reach, unless other text or a picture
  /// is there.
  bool _hitWideBlock(BoxHitTestResult result, Offset position) {
    if (_blockSources.isEmpty ||
        !_hitUnreachable(BoxHitTestResult(), position, blocks: true)) {
      return false;
    }
    final others = BoxHitTestResult();
    super.hitTest(others, position: position);
    if (others.path.any(
      (entry) => entry.target is RenderParagraph || entry.target is RenderImage,
    )) {
      return false;
    }
    return _hitUnreachable(result, position, blocks: true);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      // Ink a box draws beyond one of its parents (a block link that
      // negative margins pull past its parent's content box) is not
      // reached through that parent: it is tested first, as it is drawn
      // over the parent.
      if (_hitUnreachable(result, position) ||
          _hitWideBlock(result, position)) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
      return super.hitTest(result, position: position);
    }
    // Above or below the view: only the ink of a registered box, and never
    // beside the view.
    if (position.dx < 0 || position.dx >= size.width) return false;
    for (final source in _sources.keys.toList().reversed) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached || !_isBelow(source, this)) {
        continue;
      }
      final transform = source.getTransformTo(this);
      if (!MatrixUtils.transformRect(transform, rect).contains(position)) {
        continue;
      }
      final inverse = _hitTransform(transform);
      if (inverse == null) continue;
      final hit = result.addWithRawTransform(
        transform: inverse,
        position: position,
        hitTest: (result, local) => source.hitTest(result, position: local),
      );
      if (hit) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
    }
    return false;
  }
}

/// The transform of a position by which a hit test undoes [transform]. The
/// inline boxes of scaled text also scale z, which it must leave alone.
Matrix4? _hitTransform(Matrix4 transform) =>
    Matrix4.tryInvert(PointerEvent.removePerspectiveTransform(transform));

extension on RenderHtmlInkOverflowScope {
  /// Hit tests the registered boxes whose ink covers [position] (in this
  /// scope's coordinates) where the normal routing cannot reach it: a box
  /// between them and this scope does not contain it.
  bool _hitUnreachable(
    BoxHitTestResult result,
    Offset position, {
    bool includeTapBands = false,
    RenderBox? subtree,
    bool? blocks,
  }) {
    final sources = blocks ?? subtree != null ? _blockSources : _sources.keys;
    for (final source in sources.toList().reversed) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached) continue;
      final path = <RenderObject>[];
      var below = false;
      for (RenderObject? node = source; node != null; node = node.parent) {
        if (identical(node, this)) {
          below = subtree == null;
          break;
        }
        path.add(node);
        if (identical(node, subtree)) {
          below = true;
          break;
        }
      }
      if (!below) continue;
      final transform = source.getTransformTo(this);
      if (!MatrixUtils.transformRect(transform, rect).contains(position)) {
        continue;
      }
      // Reachable when every box on the way contains the position.
      var reachable = true;
      for (final node in path.skip(1)) {
        if (node is! RenderBox || !node.hasSize) continue;
        final local = MatrixUtils.transformPoint(
          Matrix4.tryInvert(node.getTransformTo(this)) ?? Matrix4.identity(),
          position,
        );
        if (!node.size.contains(local)) {
          reachable = false;
          break;
        }
      }
      if (reachable) continue;
      // A box on the way that takes no pointers keeps them from the ink.
      if (path.any(
        (node) =>
            node is RenderIgnorePointer && node.ignoring ||
            node is RenderAbsorbPointer && node.absorbing ||
            node is RenderOffstage && node.offstage,
      )) {
        continue;
      }
      final inverse = _hitTransform(transform);
      if (inverse == null) continue;
      final hit = result.addWithRawTransform(
        transform: inverse,
        position: position,
        hitTest: (result, local) {
          final hitTestInk = includeTapBands ? _sources[source] : null;
          return hitTestInk?.call(result, local) ??
              source.hitTest(result, position: local);
        },
      );
      if (!hit) continue;
      // The boxes on the way take the hit too, innermost first, as the
      // normal routing adds them: a link's listener among them reports it.
      for (final node in path.skip(1)) {
        if (node is! RenderBox) continue;
        final inverse = _hitTransform(node.getTransformTo(this));
        if (inverse == null) continue;
        result.addWithRawTransform(
          transform: inverse,
          position: position,
          hitTest: (result, local) {
            result.add(BoxHitTestEntry(node, local));
            return true;
          },
        );
      }
      return true;
    }
    return false;
  }
}

/// The view's clip: its bounds, extended vertically (never horizontally)
/// by the ink of the inline boxes registered with the enclosing
/// [HtmlInkOverflowScope]. Without a scope it clips like a `ClipRect`.
/// Internal.
@internal
class HtmlInkOverflowClip extends SingleChildRenderObjectWidget {
  /// Clips [child] to its bounds and the registered ink above and below.
  const HtmlInkOverflowClip({super.key, super.child});

  @override
  RenderHtmlInkOverflowClip createRenderObject(BuildContext context) =>
      RenderHtmlInkOverflowClip();
}

/// The render object of [HtmlInkOverflowClip]. Internal.
///
/// A [RenderClipRect] (with a hard edge) whose rectangle is [clipRect], so
/// tools that look for clips in the render tree (tests, layout probes)
/// see the view's clip as one.
@internal
class RenderHtmlInkOverflowClip extends RenderClipRect {
  /// Creates the view's clip.
  RenderHtmlInkOverflowClip() : super(clipBehavior: Clip.hardEdge);

  RenderHtmlInkOverflowScope? _scope;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scope = RenderHtmlInkOverflowScope.of(this);
    _scope?._clips.add(this);
  }

  @override
  void detach() {
    _scope?._clips.remove(this);
    _scope = null;
    super.detach();
  }

  /// The rectangle painting is clipped to, in this box's coordinates.
  Rect get clipRect {
    final bounds = Offset.zero & size;
    final ink = _scope?.inkBoundsIn(this);
    if (ink == null) return bounds;
    return Rect.fromLTRB(
      0,
      math.min(0, ink.top),
      size.width,
      math.max(size.height, ink.bottom),
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => clipRect;

  @override
  bool get alwaysNeedsCompositing => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      layer = null;
      return;
    }
    // Paints the child itself: RenderClipRect.paint would push a second
    // clip with the same layer.
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      clipRect,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }

  @override
  void dispose() {
    layer = null;
    super.dispose();
  }
}

/// How much of the width of [box], from its left edge ([fromRight]: from its
/// right edge), [view] shows: up to the view's own edge, the edge of a clip
/// between them, or the box beside it (the next column of a table, the text
/// after an inline box), which content reaching past [box] would cover. A
/// box between them that scrolls shows all of its content.
/// Called while the view's scope lets it look at the boxes between them.
@internal
double htmlShownWidth(RenderBox box, RenderBox view, {bool fromRight = false}) {
  var visible = Rect.largest;
  void limit(RenderObject target, Rect rect) => visible = visible.intersect(
    MatrixUtils.transformRect(target.getTransformTo(view), rect),
  );
  final contents = view is RenderHtmlInkOverflowScope
      ? view._contents
      : <RenderObject, _Contents>{};
  _Contents contentsOf(RenderObject parent) =>
      contents[parent] ??= _Contents(parent);
  RenderObject node = box;
  while (true) {
    final parent = node.parent;
    if (parent == null ||
        identical(node, view) ||
        parent is HtmlAdaptiveBox && parent.scrollsContent) {
      limit(node, Offset.zero & (node as RenderBox).size);
      break;
    }
    if (!identical(parent, view)) {
      final clip = parent.describeApproximatePaintClip(node);
      if (clip != null) limit(parent, clip);
      // An absolutely positioned box is drawn over the content around it.
      if (node is RenderBox &&
          parent is! RenderCssAbsoluteLayer &&
          contentsOf(parent).hasBeside(node, left: fromRight)) {
        // Its content may still reach past it vertically.
        final own = MatrixUtils.transformRect(
          node.getTransformTo(view),
          Offset.zero & node.size,
        );
        visible = Rect.fromLTRB(
          math.max(visible.left, own.left),
          visible.top,
          math.min(visible.right, own.right),
          visible.bottom,
        );
      }
    }
    node = parent;
  }
  final own = MatrixUtils.transformRect(
    box.getTransformTo(view),
    Offset.zero & box.size,
  );
  return fromRight ? own.right - visible.left : visible.right - own.left;
}

/// Where the children of a box lie, or the words and inline boxes of a
/// paragraph: a box with many wide children is asked about each of them.
class _Contents {
  _Contents(this._parent) {
    final parent = _parent;
    if (parent is RenderParagraph) {
      // White space at the end of the line hangs past the box.
      final text = parent.text.toPlainText(includeSemanticsLabels: false);
      for (final word in RegExp(r'\S+').allMatches(text)) {
        for (final box in parent.getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        )) {
          if (box.right > box.left) _rects.add(box.toRect());
        }
      }
    } else {
      parent.visitChildren((child) {
        if (child is! RenderBox || !child.hasSize || child.size.isEmpty) return;
        _rects.add(_rectOf(child));
      });
    }
    _rects.sort((a, b) => a.top.compareTo(b.top));
    for (final rect in _rects) {
      _reach.add(_reach.isEmpty ? rect : _reach.last.expandToInclude(rect));
    }
  }

  final RenderObject _parent;

  /// The rectangles from the top one down.
  final _rects = <Rect>[];

  /// The bounds of each rectangle and those before it.
  final _reach = <Rect>[];

  Rect _rectOf(RenderBox child) => MatrixUtils.transformRect(
    child.getTransformTo(_parent),
    Offset.zero & child.size,
  );

  /// Whether something lies beside [child], on its right side, or with
  /// [left] on its left side.
  bool hasBeside(RenderBox child, {required bool left}) {
    final own = _rectOf(child);
    bool beside(Rect rect) =>
        rect.bottom > own.top + 0.5 &&
        (left ? rect.left < own.left - 0.5 : rect.right > own.right + 0.5);
    // The first rectangle that starts below the child.
    var from = 0;
    var to = _rects.length;
    while (from < to) {
      final middle = (from + to) >> 1;
      if (_rects[middle].top < own.bottom - 0.5) {
        from = middle + 1;
      } else {
        to = middle;
      }
    }
    for (var i = from - 1; i >= 0 && beside(_reach[i]); i--) {
      if (beside(_rects[i])) return true;
    }
    return false;
  }
}
