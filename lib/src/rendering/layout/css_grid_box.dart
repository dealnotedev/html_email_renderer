import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../analysis/html_render_report.dart' show HtmlWideContentKind;
import 'dry_baseline.dart';
import 'vertical_align_box.dart';
import 'wide_content.dart' show HtmlWideContentSource, htmlWideChildrenRect;

/// One column track of a [CssGridBox]: a fixed size, a share of the
/// container's width, a flexible `fr` share of the space left, or sized to
/// its content.
@immutable
class CssGridTrack {
  /// A track [px] wide.
  const CssGridTrack.fixed(double this.px) : percent = null, fr = null;

  /// A track taking [percent] of the container's width.
  const CssGridTrack.percent(double this.percent) : px = null, fr = null;

  /// A track taking [fr] shares of the space the others leave.
  const CssGridTrack.flex(double this.fr) : px = null, percent = null;

  /// A track sized between the min-content and max-content widths of its
  /// items.
  const CssGridTrack.auto() : px = null, percent = null, fr = null;

  /// The fixed width, or null.
  final double? px;

  /// The width in percent of the container's, or null.
  final double? percent;

  /// The flex factor, or null.
  final double? fr;

  /// Whether the track is sized to its content.
  bool get isAuto => px == null && percent == null && fr == null;

  @override
  bool operator ==(Object other) =>
      other is CssGridTrack &&
      other.px == px &&
      other.percent == percent &&
      other.fr == fr;

  @override
  int get hashCode => Object.hash(px, percent, fr);

  @override
  String toString() => px != null
      ? '${px}px'
      : percent != null
      ? '$percent%'
      : fr != null
      ? '${fr}fr'
      : 'auto';
}

/// A grid container with explicit column tracks: its children fill the
/// columns row by row, each row as tall as its tallest item, to which the
/// others stretch.
///
/// Used for `display:grid` instead of a Flutter [Table]: a table lays every
/// cell out twice, which doubles the work at each level of nested grids, and
/// announces a layout grid as a data table to assistive technologies.
class CssGridBox extends MultiChildRenderObjectWidget {
  /// Creates a grid of [children] in [tracks].
  const CssGridBox({
    super.key,
    required this.tracks,
    this.columnGap = 0,
    this.rowGap = 0,
    this.textDirection = TextDirection.ltr,
    required super.children,
  });

  /// The column tracks, in the inline direction.
  final List<CssGridTrack> tracks;

  /// The space between columns and between rows, in px.
  final double columnGap, rowGap;

  /// The direction the columns run in.
  final TextDirection textDirection;

  @override
  RenderCssGridBox createRenderObject(BuildContext context) => RenderCssGridBox(
    tracks: tracks,
    columnGap: columnGap,
    rowGap: rowGap,
    textDirection: textDirection,
  );

  @override
  void updateRenderObject(BuildContext context, RenderCssGridBox renderObject) {
    renderObject
      ..tracks = tracks
      ..columnGap = columnGap
      ..rowGap = rowGap
      ..textDirection = textDirection;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IterableProperty('tracks', tracks))
      ..add(DoubleProperty('columnGap', columnGap))
      ..add(DoubleProperty('rowGap', rowGap))
      ..add(EnumProperty('textDirection', textDirection));
  }
}

/// The parent data of a [RenderCssGridBox] child: its offset and its last
/// measurement.
class CssGridParentData extends ContainerBoxParentData<RenderBox> {
  /// The constraints the child was last measured with, and the height it
  /// had for them. See [RenderCssGridBox.performLayout].
  BoxConstraints? measuredConstraints;

  /// The child's height for [measuredConstraints].
  double measuredHeight = 0;
}

/// The render object of [CssGridBox].
class RenderCssGridBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, CssGridParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, CssGridParentData>
    implements HtmlWideContentSource {
  /// Creates a grid container.
  RenderCssGridBox({
    required this._tracks,
    this._columnGap = 0,
    this._rowGap = 0,
    this._textDirection = TextDirection.ltr,
  });

  List<CssGridTrack> _tracks;

  /// See [CssGridBox.tracks].
  List<CssGridTrack> get tracks => _tracks;
  set tracks(List<CssGridTrack> value) {
    if (listEquals(value, _tracks)) return;
    _tracks = value;
    markNeedsLayout();
  }

  double _columnGap;

  /// See [CssGridBox.columnGap].
  double get columnGap => _columnGap;
  set columnGap(double value) {
    if (value == _columnGap) return;
    _columnGap = value;
    markNeedsLayout();
  }

  double _rowGap;

  /// See [CssGridBox.rowGap].
  double get rowGap => _rowGap;
  set rowGap(double value) {
    if (value == _rowGap) return;
    _rowGap = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;

  /// See [CssGridBox.textDirection].
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  HtmlWideContentKind get wideContentKind => HtmlWideContentKind.block;

  @override
  Rect? get wideContentRect => htmlWideChildrenRect(this);

  /// How many times a grid layout (or dry layout) ran, for tests that check
  /// that nested containers lay out in linear time.
  @visibleForTesting
  static int debugLayoutCount = 0;

  /// Whether a child (or a property) may have changed since the last layout.
  /// While false, a child's measurement for unchanged constraints is reused.
  bool _mayHaveChanged = true;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    super.markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! CssGridParentData) {
      child.parentData = CssGridParentData();
    }
  }

  // --- Columns ---

  /// The min-content and max-content widths of the `auto` tracks (0 for the
  /// others), or of [all] tracks without a fixed width.
  ({List<double> min, List<double> max}) _contentWidths([bool all = false]) =>
      cssDryMemo(this, #gridContentWidths, all, () {
        final min = List<double>.filled(_tracks.length, 0);
        final max = List<double>.filled(_tracks.length, 0);
        var column = 0;
        for (var child = firstChild; child != null; child = childAfter(child)) {
          if (_tracks[column].isAuto || all && _tracks[column].px == null) {
            min[column] = math.max(
              min[column],
              child.getMinIntrinsicWidth(double.infinity),
            );
            max[column] = math.max(
              max[column],
              child.getMaxIntrinsicWidth(double.infinity),
            );
          }
          column = (column + 1) % _tracks.length;
        }
        return (min: min, max: max);
      });

  /// The width of the columns and of the gap between them in a container of
  /// [constraints]: the `auto` tracks take their max-content width and give
  /// up what does not fit, in equal parts, down to their min-content width;
  /// the `fr` tracks share the space left. Without an `fr` track, space left
  /// in a container of definite width widens every track and gap alike (CSS
  /// widens the `auto` tracks only).
  ({List<double> widths, double gap}) _layoutColumns(
    BoxConstraints constraints,
  ) {
    final content = _contentWidths();
    final count = _tracks.length;
    final available = constraints.maxWidth;
    final widths = List<double>.filled(count, 0);
    var gap = _columnGap;
    var used = gap * (count - 1);
    var factors = 0.0;
    for (var i = 0; i < count; i++) {
      final track = _tracks[i];
      widths[i] = track.isAuto
          ? content.max[i]
          : track.px ??
                (track.percent != null && available.isFinite
                    ? track.percent! / 100 * available
                    : 0);
      used += widths[i];
      factors += track.fr ?? 0;
    }
    final target = factors > 0 && available.isFinite
        ? available
        : constraints.minWidth;
    if (used < target) {
      final free = target - used;
      if (factors > 0) {
        for (var i = 0; i < count; i++) {
          if (_tracks[i].fr case final fr?) widths[i] = free * fr / factors;
        }
      } else {
        final share = free / (gap > 0 ? count * 2 - 1 : count);
        for (var i = 0; i < count; i++) {
          widths[i] += share;
        }
        if (gap > 0) gap += share;
      }
    } else {
      var deficit = used - available;
      var shrinkable = [
        for (var i = 0; i < count; i++)
          if (widths[i] > content.min[i] && _tracks[i].isAuto) i,
      ];
      // Each pass takes the whole deficit, or shrinks a track to its minimum.
      while (deficit > precisionErrorTolerance && shrinkable.isNotEmpty) {
        final share = deficit / shrinkable.length;
        final left = <int>[];
        for (final i in shrinkable) {
          final width = math.max(content.min[i], widths[i] - share);
          deficit -= widths[i] - width;
          widths[i] = width;
          if (width > content.min[i]) left.add(i);
        }
        shrinkable = left;
      }
    }
    return (widths: widths, gap: gap);
  }

  double _intrinsicWidth(List<double> content) {
    if (firstChild == null) return 0;
    var width = _columnGap * (_tracks.length - 1);
    for (var i = 0; i < _tracks.length; i++) {
      width += _tracks[i].px ?? content[i];
    }
    return width;
  }

  // A percentage or `fr` of an indefinite width adds nothing.
  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicWidth(_contentWidths().min);

  // A box shrinks to its grid: a percentage track is as wide as its items,
  // and an `fr` is the most that an item asks for one.
  @override
  double computeMaxIntrinsicWidth(double height) {
    final widths = [..._contentWidths(true).max];
    var unit = 0.0;
    for (var i = 0; i < widths.length; i++) {
      final fr = _tracks[i].fr;
      if (fr != null) unit = math.max(unit, widths[i] / math.max(1, fr));
    }
    for (var i = 0; i < widths.length; i++) {
      final fr = _tracks[i].fr;
      if (fr != null) widths[i] = unit * fr;
    }
    return _intrinsicWidth(widths);
  }

  // --- Rows ---

  /// The height of each row whose items are [heightOf] tall at their
  /// column's width.
  List<double> _rowHeights(
    List<double> widths,
    double Function(RenderBox child, double width) heightOf,
  ) {
    final rows = <double>[];
    var column = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (column == 0) rows.add(0);
      rows.last = math.max(rows.last, heightOf(child, widths[column]));
      column = (column + 1) % widths.length;
    }
    return rows;
  }

  double _gridHeight(List<double> rows) => rows.isEmpty
      ? 0
      : rows.fold(_rowGap * (rows.length - 1), (sum, row) => sum + row);

  double _gridWidth(({List<double> widths, double gap}) columns) => columns
      .widths
      .fold(columns.gap * (columns.widths.length - 1), (sum, w) => sum + w);

  double _intrinsicHeight(double width) => _gridHeight(
    _rowHeights(
      _layoutColumns(BoxConstraints.tightForFinite(width: width)).widths,
      (child, width) => child.getMaxIntrinsicHeight(width),
    ),
  );

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      cssDryMemo(this, #gridDryLayout, constraints, () {
        if (firstChild == null) return constraints.constrain(Size.zero);
        debugLayoutCount++;
        final columns = _layoutColumns(constraints);
        final rows = _rowHeights(
          columns.widths,
          (child, width) =>
              child.getDryLayout(BoxConstraints.tightFor(width: width)).height,
        );
        return constraints.constrain(
          Size(_gridWidth(columns), _gridHeight(rows)),
        );
      });

  // A box beside the grid aligns with its bottom edge, not with the text of
  // its first row.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => null;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => null;

  // --- Layout ---

  @override
  void performLayout() {
    // Each item is measured at its column's width and then stretched to its
    // row, two different constraints: a nested grid inside it would lay its
    // own items out twice per layout of this one, doubling the work per
    // nesting level. As in a flex container, an item of a grid in which
    // nothing changed keeps its measurement, and stretching it again to the
    // same row returns at once.
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    if (firstChild == null) {
      size = constraints.constrain(Size.zero);
      return;
    }
    debugLayoutCount++;
    final columns = _layoutColumns(constraints);
    final widths = columns.widths;
    final rows = _rowHeights(widths, (child, width) {
      final data = child.parentData! as CssGridParentData;
      final measure = BoxConstraints.tightFor(width: width);
      if (!reuse || data.measuredConstraints != measure) {
        child.layout(measure, parentUsesSize: true);
        data
          ..measuredConstraints = measure
          ..measuredHeight = child.size.height;
      }
      return data.measuredHeight;
    });
    final gridWidth = _gridWidth(columns);
    final lefts = <double>[];
    var x = 0.0;
    for (final width in widths) {
      lefts.add(
        _textDirection == TextDirection.ltr ? x : gridWidth - x - width,
      );
      x += width + columns.gap;
    }
    var column = 0;
    var row = 0;
    var top = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(
        stretchedCellConstraints(widths[column], rows[row]),
        parentUsesSize: true,
      );
      (child.parentData! as CssGridParentData).offset = Offset(
        lefts[column],
        top,
      );
      if (++column == widths.length) {
        column = 0;
        top += rows[row++] + _rowGap;
      }
    }
    size = constraints.constrain(Size(gridWidth, _gridHeight(rows)));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      // The semantics box around an item only hits inside the item's area;
      // content that reaches out of it is hit where it is drawn.
      final item = child is RenderSemanticsAnnotations ? child.child : child;
      if (item == null) continue;
      if (result.addWithPaintOffset(
        offset: (child.parentData! as CssGridParentData).offset,
        position: position,
        hitTest: (result, position) => item.hitTest(result, position: position),
      )) {
        return true;
      }
    }
    return false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IterableProperty('tracks', _tracks))
      ..add(DoubleProperty('columnGap', _columnGap))
      ..add(DoubleProperty('rowGap', _rowGap))
      ..add(EnumProperty('textDirection', _textDirection));
  }
}
