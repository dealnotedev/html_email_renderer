import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_tokenizer.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/css_grid_box.dart';
import '../layout/float_flow.dart';
import '../layout/layout_nesting.dart';
import 'build_session.dart';
import 'margin_collapse.dart';
import 'predicates.dart';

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

  /// The longest track list laid out as a grid.
  static const _maxTracks = 100;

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

  /// The column tracks of [value], or null for a list this layout does not
  /// model.
  List<CssGridTrack>? _tracks(String value, HtmlStyle style) {
    final tracks = <CssGridTrack>[];
    var repeating = false;
    bool add(CssComponentValue component) {
      if (component is CssSimpleBlock) return true; // [line names]
      if (component is CssDimensionToken &&
          cssEqualsIgnoreCase(component.unit, 'fr')) {
        if (!component.value.isFinite || component.value < 0) return false;
        tracks.add(CssGridTrack.flex(component.value));
        return true;
      }
      if (component is CssIdentToken) {
        switch (CssValues.ident(component)) {
          case 'auto' || 'min-content' || 'max-content':
            tracks.add(const CssGridTrack.auto());
            return true;
        }
        return false;
      }
      if (component is CssFunction) {
        final name = cssAsciiLowerCase(component.name);
        final arguments = CssValues.splitCommas(component.arguments);
        switch (name) {
          // A repeat() inside another, or one without a track, is invalid.
          case 'repeat' when arguments.length == 2 && !repeating:
            final count = arguments.first.length == 1
                ? CssValues.number(arguments.first.single)
                : null;
            if (count == null || count < 1 || count > 100) return false;
            final before = tracks.length;
            repeating = true;
            for (var i = 0; i < count.floor(); i++) {
              for (final repeated in arguments.last) {
                if (!add(repeated) || tracks.length > _maxTracks) return false;
              }
              if (tracks.length == before) return false;
            }
            repeating = false;
            return true;
          case 'minmax' when arguments.length == 2:
            final max = arguments.last;
            if (max.length != 1) return false;
            final before = tracks.length;
            if (!add(max.single)) return false;
            // `minmax(0, 1fr)`, `minmax(200px, 1fr)`: the max decides,
            // except that an auto or content max is the min's size.
            if (tracks.length == before + 1 &&
                tracks.last.isAuto &&
                arguments.first.length == 1) {
              tracks.removeLast();
              if (!add(arguments.first.single)) {
                tracks.add(const CssGridTrack.auto());
              }
            }
            return true;
          case 'fit-content':
            tracks.add(const CssGridTrack.auto());
            return true;
        }
      }
      final length = CssValues.length(component, negative: false);
      if (length == null || length.isAuto) return false;
      if (length.unit == CssLengthUnit.percent) {
        tracks.add(CssGridTrack.percent(length.value));
        return true;
      }
      if (length.hasPercentage) return false;
      final px = length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: session.rootStyle.resolvedFontSize,
      );
      if (px == null || !px.isFinite) return false;
      tracks.add(CssGridTrack.fixed(math.max(0, px)));
      return true;
    }

    for (final component in CssValues.words(value)) {
      if (!add(component)) return null;
      if (tracks.length > _maxTracks) return null;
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
    List<CssGridTrack> tracks,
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
        // An item sits at the start of its area, whatever the container's
        // legacy alignment.
        if (style.blockAlign != null) {
          style = style.merge(const HtmlStyle(blockAlign: TextAlign.start));
        }
        final results = session.walk.buildNode(
          node,
          ctx.childInherited,
          resolvedStyle: style,
          formattingRoot: true,
        );
        if (results.isEmpty) continue;
        final cell = session.blocks.flow(results, style);
        final facts = node is dom.Element
            ? session.facts.of(node, style)
            : null;
        cells.add(
          // Read item by item, not line by line across the columns, like
          // the cells of a layout table.
          facts != null &&
                  (facts.hasVisibleText ||
                      facts.hasImage ||
                      facts.hasLink ||
                      facts.hasFormControl)
              ? Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: cell,
                )
              : cell,
        );
      }
    });
    final Widget grid = cells.isEmpty
        ? const SizedBox.shrink()
        : CssGridBox(
            tracks: tracks,
            columnGap: _gap(declarations['column-gap'], ctx.style),
            rowGap: _gap(declarations['row-gap'], ctx.style),
            textDirection: ctx.style.textDirection ?? TextDirection.ltr,
            children: cells,
          );
    return session.boxes.decorate(grid, ctx.style, verticalMargins: false);
  }
}
