import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_tokenizer.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/float_flow.dart';
import '../layout/layout_nesting.dart';
import 'build_session.dart';
import 'margin_collapse.dart';
import 'predicates.dart';

/// One column track of a grid: a fixed size, a share of the container's
/// width, a flexible `fr` share of the space left, or sized to its content.
@immutable
class _Track {
  const _Track.fixed(double this.px) : percent = null, fr = null;
  const _Track.percent(double this.percent) : px = null, fr = null;
  const _Track.flex(double this.fr) : px = null, percent = null;
  const _Track.auto() : px = null, percent = null, fr = null;

  final double? px;
  final double? percent;
  final double? fr;

  TableColumnWidth get width {
    if (px case final px?) return FixedColumnWidth(px);
    if (percent case final percent?) return FractionColumnWidth(percent / 100);
    if (fr case final fr?) return FlexColumnWidth(fr);
    return const IntrinsicColumnWidth();
  }
}

/// `display:grid` containers with an explicit list of column tracks
/// (`grid-template-columns: 1fr 1fr`, `200px auto`, `repeat(3, 1fr)`): the
/// items fill the columns row by row, in source order, each row as tall as
/// its tallest item (items stretch, `align-items: normal`), with
/// `column-gap` and `row-gap` between them.
///
/// Anything this does not model (named areas, items placed with
/// `grid-column`/`grid-row`, `auto-fill` repetitions, column flow) leaves
/// the container a block whose items stack, as before.
class GridLayout {
  GridLayout(this.session);

  final BuildSession session;

  /// [element] laid out as a grid, or null when it is not a block grid
  /// container this layout supports.
  List<HtmlBuildResult>? buildGridElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final declarations = session.owner.computedDeclarationsFor(element);
    final display = declarations['display'];
    if (display == null || CssValues.displayKeyword(display) != 'grid') {
      return null;
    }
    if (!session.canNestBox ||
        !canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      return null;
    }
    final areas = declarations['grid-template-areas']?.trim().toLowerCase();
    if (areas != null && areas != 'none') return null;
    final flow = declarations['grid-auto-flow']?.trim().toLowerCase();
    if (flow != null &&
        flow != 'row' &&
        flow != 'dense' &&
        flow != 'row dense') {
      return null;
    }
    final template =
        declarations['grid-template-columns'] ??
        _columnsOf(declarations['grid-template']);
    final tracks = template == null ? null : _tracks(template, ctx.style);
    if (tracks == null || tracks.length < 2) return null;
    final items = <dom.Node>[];
    for (final node in element.nodes) {
      if (node is dom.Comment) continue;
      if (node is dom.Text) {
        if (isCollapsibleWhitespaceOnly(node.text)) continue;
        items.add(node);
        continue;
      }
      if (node is! dom.Element) continue;
      final item = session.owner.computedDeclarationsFor(node);
      for (final property in _placement) {
        if (item[property] case final value?
            when value.trim().toLowerCase() != 'auto') {
          return null;
        }
      }
      items.add(node);
    }
    return [
      BlockResult.collapsible(
        avoidingFloats(
          nestLayout(
            session.owner,
            () => _buildGrid(element, ctx, items, tracks, declarations),
          ),
          ctx.style,
          session.rootStyle.resolvedFontSize,
        ),
        margins: ownMarginsOf(ctx.style, session.rootStyle.resolvedFontSize),
      ),
    ];
  }

  static const _placement = [
    'grid-column',
    'grid-column-start',
    'grid-column-end',
    'grid-row',
    'grid-row-start',
    'grid-row-end',
    'grid-area',
  ];

  /// The columns part of a `grid-template` shorthand (`rows / columns`).
  static String? _columnsOf(String? template) {
    if (template == null) return null;
    final slash = template.indexOf('/');
    return slash < 0 ? null : template.substring(slash + 1);
  }

  static const _maxTracks = 100;

  /// A single track breadth. A minmax() argument can be a breadth but
  /// cannot contain another minmax() or a list of repeated tracks.
  _Track? _breadth(CssComponentValue component, HtmlStyle style) {
    if (component is CssDimensionToken &&
        cssEqualsIgnoreCase(component.unit, 'fr')) {
      if (!component.value.isFinite || component.value < 0) return null;
      return _Track.flex(component.value);
    }
    if (component is CssIdentToken) {
      return switch (CssValues.ident(component)) {
        'auto' || 'min-content' || 'max-content' => const _Track.auto(),
        _ => null,
      };
    }
    final length = CssValues.length(component, negative: false);
    if (length == null || length.isAuto) return null;
    if (length.unit == CssLengthUnit.percent) {
      return _Track.percent(length.value);
    }
    if (length.hasPercentage) return null;
    final px = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    if (px == null || !px.isFinite) return null;
    return _Track.fixed(math.max(0, px));
  }

  _Track? _track(CssComponentValue component, HtmlStyle style) {
    if (component is CssFunction) {
      switch (cssAsciiLowerCase(component.name)) {
        case 'minmax':
          final arguments = CssValues.splitCommas(component.arguments);
          if (arguments.length != 2 ||
              arguments.first.length != 1 ||
              arguments.last.length != 1) {
            return null;
          }
          final min = _breadth(arguments.first.single, style);
          final max = _breadth(arguments.last.single, style);
          if (min == null || min.fr != null || max == null) return null;
          // The max decides, except that an auto or content max uses the min.
          return max.px == null && max.percent == null && max.fr == null
              ? min
              : max;
        case 'fit-content':
          return const _Track.auto();
      }
    }
    return _breadth(component, style);
  }

  /// Only the top-level list accepts repeat(). Parse each pattern once,
  /// including its line names, and bound the expanded size before copying.
  List<_Track>? _tracks(String value, HtmlStyle style) {
    final tracks = <_Track>[];
    bool addTrack(CssComponentValue component) {
      if (component is CssSimpleBlock) {
        return component.open == CssTokenType.leftBracket; // [line names]
      }
      if (tracks.length >= _maxTracks) return false;
      final track = _track(component, style);
      if (track == null) return false;
      tracks.add(track);
      return true;
    }

    for (final component in CssValues.words(value)) {
      if (component is! CssFunction ||
          !cssEqualsIgnoreCase(component.name, 'repeat')) {
        if (!addTrack(component)) return null;
        continue;
      }
      final arguments = CssValues.splitCommas(component.arguments);
      if (arguments.length != 2 || arguments.first.length != 1) return null;
      final count = CssValues.number(arguments.first.single, min: 1);
      final start = tracks.length;
      if (count == null || count > _maxTracks - start || count % 1 != 0) {
        return null;
      }
      for (final track in arguments.last) {
        if (!addTrack(track)) return null;
      }
      final length = tracks.length - start;
      if (length == 0 || length * count > _maxTracks - start) return null;
      final pattern = tracks.sublist(start);
      for (var i = 1; i < count; i++) {
        tracks.addAll(pattern);
      }
    }
    return tracks;
  }

  /// A `row-gap`/`column-gap` value in px (`normal` is 0).
  double _gap(String? value, HtmlStyle style) {
    if (value == null) return 0;
    final length = CssValues.lengthOf(value, percentages: false);
    final px = length?.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    return px != null && px.isFinite && px > 0 ? px : 0;
  }

  Widget _buildGrid(
    dom.Element element,
    HtmlRenderContext ctx,
    List<dom.Node> nodes,
    List<_Track> tracks,
    Map<String, String> declarations,
  ) {
    final cells = <Widget>[];
    session.nestBox(() {
      for (final node in nodes) {
        // Grid items are blockified, and each is a formatting context of
        // its own.
        var style = node is dom.Element
            ? session.resolver.resolve(node, ctx.childInherited)
            : ctx.childInherited;
        if (style.display == CssDisplay.none) continue;
        if (node is dom.Element &&
            (style.display == CssDisplay.inline ||
                style.display == CssDisplay.inlineBlock)) {
          style = style.merge(const HtmlStyle(display: CssDisplay.block));
        }
        final results = session.walk.buildNode(
          node,
          ctx.childInherited,
          resolvedStyle: style,
          formattingRoot: true,
        );
        if (results.isEmpty) continue;
        cells.add(session.blocks.flow(results, style));
      }
    });
    final columnGap = _gap(declarations['column-gap'], ctx.style);
    final rowGap = _gap(declarations['row-gap'], ctx.style);
    final columns = tracks.length;
    final widths = <int, TableColumnWidth>{};
    for (var i = 0; i < columns; i++) {
      final index = columnGap > 0 ? i * 2 : i;
      widths[index] = tracks[i].width;
      if (columnGap > 0 && i < columns - 1) {
        widths[index + 1] = FixedColumnWidth(columnGap);
      }
    }
    final rows = <TableRow>[];
    for (var start = 0; start < cells.length; start += columns) {
      if (rows.isNotEmpty && rowGap > 0) {
        rows.add(
          TableRow(
            children: [
              for (var i = 0; i < widths.length; i++) SizedBox(height: rowGap),
            ],
          ),
        );
      }
      rows.add(
        TableRow(
          children: [
            for (var i = 0; i < columns; i++) ...[
              if (start + i < cells.length)
                cells[start + i]
              else
                const SizedBox.shrink(),
              if (columnGap > 0 && i < columns - 1) const SizedBox.shrink(),
            ],
          ],
        ),
      );
    }
    Widget grid = rows.isEmpty
        ? const SizedBox.shrink()
        : Table(
            columnWidths: widths,
            textDirection: ctx.style.textDirection ?? TextDirection.ltr,
            defaultVerticalAlignment:
                TableCellVerticalAlignment.intrinsicHeight,
            children: rows,
          );
    grid = session.boxes.decorate(grid, ctx.style, verticalMargins: false);
    return grid;
  }
}
