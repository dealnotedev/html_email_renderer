import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../analysis/html_render_report.dart' show HtmlWideContentKind;
import '../../css/html_style.dart' show CssTextIndent;
import '../html_build_result.dart' show InlineSpacerSpan;
import '../text_wrapping.dart';
import 'fitting_width.dart';
import 'inline_advances.dart';
import 'inline_box_fragments.dart' show lineBreaksAfter;
import 'inline_text_indent.dart' show resolveTextIndent;
import 'wide_content.dart' show HtmlWideContentSource;

/// Measures alternate break opportunities for min-content only. Inline boxes
/// keep their own intrinsic widths and the visible paragraph uses the engine's
/// normal fallback breaking for overflow-wrap:anywhere.
class ParagraphMinWidth extends SingleChildRenderObjectWidget {
  const ParagraphMinWidth({
    super.key,
    this.breaks = const [],
    bool? wraps,
    this.indent,
    this.preformatted = false,
    super.child,
  }) : wraps = wraps ?? breaks.length > 0;

  /// The extra break opportunities.
  final List<int> breaks;

  /// Whether the paragraph wraps; its min-content width is then measured
  /// without a line limit (a `-webkit-line-clamp:1` paragraph, for which
  /// the text engine reports its whole line). A paragraph that does not
  /// wrap is as wide as its longest line.
  final bool wraps;

  /// The paragraph's `text-indent`, whose box starts the text; null without
  /// one. The line may not break between it and the first word: that word
  /// counts with its indentation (negative: without the part of it before
  /// the start edge), as in Chrome.
  final CssTextIndent? indent;

  /// Whether the text is preformatted (`white-space: pre`), for
  /// `HtmlRenderReport.wideContent`.
  final bool preformatted;

  /// How many text layouts min-content measurements made (for tests that
  /// bound the work: one per measured paragraph).
  @visibleForTesting
  static int debugLayoutCount = 0;

  /// The length of the text the last min-content measurement laid out
  /// (for tests: the isolated segments are not part of it).
  @visibleForTesting
  static int debugLastMeasuredLength = 0;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderParagraphMinWidth(breaks, wraps, indent)
        ..preformatted = preformatted;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderParagraphMinWidth)
      ..breaks = breaks
      ..wraps = wraps
      ..indent = indent
      ..preformatted = preformatted;
  }
}

class _RenderParagraphMinWidth extends RenderProxyBox
    implements HtmlFittingWidth, HtmlWideContentSource {
  _RenderParagraphMinWidth(this._breaks, this._wraps, this._indent);

  List<int> _breaks;
  set breaks(List<int> value) {
    if (identical(_breaks, value)) return;
    _breaks = value;
    markNeedsLayout();
  }

  bool _wraps;
  set wraps(bool value) {
    if (value == _wraps) return;
    _wraps = value;
    markNeedsLayout();
  }

  CssTextIndent? _indent;
  set indent(CssTextIndent? value) {
    if (value == _indent) return;
    _indent = value;
    markNeedsLayout();
  }

  // A line that `text-indent` starts before the paragraph's box is hit
  // where it is drawn, outside this box too (see RenderTextIndent).
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!(child?.hitTest(result, position: position) ?? false)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  // The paragraph's baseline or none (RenderProxyBox treats none as
  // unsupported in debug builds).
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(constraints, baseline);

  /// See [ParagraphMinWidth.preformatted].
  bool preformatted = false;

  @override
  HtmlWideContentKind get wideContentKind => preformatted
      ? HtmlWideContentKind.preformatted
      : HtmlWideContentKind.block;

  /// A line that does not wrap is as wide as its text.
  @override
  Rect? get wideContentRect {
    final paragraph = _wraps ? null : _paragraph;
    if (paragraph == null || paragraph.overflow != TextOverflow.visible) {
      return null;
    }
    final width = getMinIntrinsicWidth(double.infinity);
    if (width <= size.width + 0.5) return null;
    return paragraph.textDirection == TextDirection.rtl
        ? Rect.fromLTRB(size.width - width, 0, size.width, size.height)
        : Offset.zero & Size(width, size.height);
  }

  /// The paragraph, or null when the child is something else.
  RenderParagraph? get _paragraph {
    // Text.rich adds a mouse region under a SelectionArea.
    RenderBox? paragraph = child;
    while (paragraph is RenderProxyBox) {
      paragraph = paragraph.child;
    }
    return paragraph is RenderParagraph && paragraph.text is TextSpan
        ? paragraph
        : null;
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    if (!_wraps) return computeMaxIntrinsicWidth(height);
    final paragraph = _paragraph;
    if (paragraph == null) return super.computeMinIntrinsicWidth(height);
    final width = _measuredMinWidth(
      paragraph,
      _breaks,
      _indent,
      (box) => box.getMinIntrinsicWidth(double.infinity),
    );
    // The first word adds up advances, without their kerning: with its
    // indentation it is not wider than the text.
    return _indent == null
        ? width
        : math.min(width, getMaxIntrinsicWidth(height));
  }

  // The engine makes the text at least as wide as its widest word, the
  // first one whole even when it starts before the start edge: the lines
  // tell the width of such text.
  @override
  double computeMaxIntrinsicWidth(double height) {
    final width = super.computeMaxIntrinsicWidth(height);
    final indent = _indent;
    final paragraph = _paragraph;
    if (paragraph == null ||
        indent == null ||
        indent.hanging ||
        resolveTextIndent(indent.length, double.infinity) >= 0 ||
        paragraph.getMinIntrinsicWidth(double.infinity) < width) {
      return width;
    }
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
    );
    try {
      painter
        ..setPlaceholderDimensions(
          _boxDimensions(
            paragraph,
            (box) => box.getMaxIntrinsicWidth(double.infinity),
          ),
        )
        ..layout();
      var widest = 0.0;
      for (final line in painter.computeLineMetrics()) {
        widest = math.max(widest, line.width);
      }
      return math.min(width, widest);
    } finally {
      painter.dispose();
    }
  }

  @override
  double fittingWidth(double available) {
    final own = getMinIntrinsicWidth(double.infinity);
    final paragraph = _wraps ? _paragraph : null;
    if (paragraph == null) return own;
    return htmlParagraphFittingWidth(
      paragraph,
      own,
      available,
      breaks: _breaks,
      indent: _indent,
    );
  }
}

/// The inline boxes of [paragraph], each as wide as [boxWidth] says, for a
/// measurement of widths.
List<PlaceholderDimensions> _boxDimensions(
  RenderParagraph paragraph,
  double Function(RenderBox box) boxWidth,
) {
  final dimensions = <PlaceholderDimensions>[];
  paragraph.visitChildren((child) {
    final box = child as RenderBox;
    final span = (box.parentData! as TextParentData).span!;
    dimensions.add(
      PlaceholderDimensions(
        size: Size(boxWidth(box), 0),
        alignment: span.alignment,
        baseline: span.baseline,
        baselineOffset: 0,
      ),
    );
  });
  return dimensions;
}

/// The min-content width of [paragraph] with the extra break opportunities
/// [breaks] and the first word moved by [indent], each inline box as wide
/// as [boxWidth] says.
double _measuredMinWidth(
  RenderParagraph paragraph,
  List<int> breaks,
  CssTextIndent? indent,
  double Function(RenderBox box) boxWidth,
) {
  final dimensions = _boxDimensions(paragraph, boxWidth);
  // The engine uses zero-width spaces for line layout but may still
  // include the whole word in minIntrinsicWidth. The segments the
  // opted-in breaks isolate are measured here from cluster advances and
  // blanked out; the engine measures the rest with all its other break
  // rules intact, in one layout of the paragraph's lines.
  final segments = isolatedSegments(
    paragraph.text as TextSpan,
    breaks,
    ClusterAdvances.of(paragraph.textScaler),
    firstWord: indent != null,
  );
  var first = segments.first;
  if (segments.firstBox case final index?) {
    final box = dimensions[index];
    first = box.size.width;
    dimensions[index] = PlaceholderDimensions(
      size: Size.zero,
      alignment: box.alignment,
      baseline: box.baseline,
      baselineOffset: 0,
    );
  }
  assert(() {
    ParagraphMinWidth.debugLayoutCount++;
    ParagraphMinWidth.debugLastMeasuredLength = segments.blanked
        .toPlainText(includeSemanticsLabels: false)
        .length;
    return true;
  }());
  final painter = TextPainter(
    text: segments.blanked,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    locale: paragraph.locale,
  );
  try {
    painter
      ..setPlaceholderDimensions(dimensions)
      ..layout();
    final widest = math.max(painter.minIntrinsicWidth, segments.widest);
    if (indent == null) return widest;
    // A percentage of an unknown width counts as zero.
    final distance = resolveTextIndent(indent.length, double.infinity);
    return indent.hanging
        ? math.max(first, widest + math.max(0, distance))
        : math.max(first + distance, widest);
  } finally {
    painter.dispose();
  }
}

/// [htmlFittingWidth] of [paragraph], whose min-content width is [own]: long
/// link-like tokens may break, and other long tokens that are not words or
/// numbers when the paragraph does not fit [available] otherwise. [breaks]
/// are the paragraph's own extra break opportunities, [indent] its
/// `text-indent`.
double htmlParagraphFittingWidth(
  RenderParagraph paragraph,
  double own,
  double available, {
  List<int> breaks = const [],
  CssTextIndent? indent,
}) {
  final text = paragraph.text;
  if (!paragraph.softWrap || text is! TextSpan) return own;
  final tokens = longTokenBreaks(text, linksOnly: own <= available);
  final boxes = <RenderBox, double>{};
  var narrower = tokens.isNotEmpty;
  paragraph.visitChildren((child) {
    final box = child as RenderBox;
    final width = _inlineFittingWidth(box, available);
    boxes[box] = width;
    narrower |= width < box.getMinIntrinsicWidth(double.infinity);
  });
  if (!narrower) return own;
  return math.min(
    own,
    _measuredMinWidth(
      paragraph,
      mergeBreaks(breaks, tokens),
      indent,
      (box) => boxes[box]!,
    ),
  );
}

/// [htmlFittingWidth] of [box], a child of a paragraph: Flutter's box that
/// draws the content of a `WidgetSpan` enlarged by the text scale, whose
/// content is measured in its own pixels.
double _inlineFittingWidth(RenderBox box, double available) {
  // `RichText` wraps each inline box to mark its place for screen readers.
  if (box is RenderSemanticsAnnotations) box = box.child ?? box;
  // A pattern, not `is`: the mixin is no subtype of RenderBox.
  final child = switch (box as RenderObject) {
    RenderObjectWithChildMixin<RenderBox>(:final child) => child,
    _ => null,
  };
  if (child != null) {
    final transform = Matrix4.identity();
    box.applyPaintTransform(child, transform);
    final scale = transform.entry(0, 0);
    if (scale > 0 && scale.isFinite && scale != 1) {
      return htmlFittingWidth(child, available / scale) * scale;
    }
  }
  return htmlFittingWidth(box, available);
}

/// The segments of [text] that the break [offsets] isolate (between two
/// break opportunities, one of them in [offsets]): the widest one's width
/// from [advances], and [text] with each of them replaced by spaces, so a
/// text layout of it no longer counts them in its min-content width.
///
/// Offsets count code units with one unit per [WidgetSpan], the scheme of
/// [ParagraphWrap.minContentBreaks]. White space, inline boxes and the text
/// edges are break opportunities; every other boundary of a segment is a
/// break of [offsets].
///
/// With [firstWord], the text's first word (after an inline box that
/// indents it) is a segment too, whose width is `first`, not counted in
/// `widest`. When another inline box (an inline-block) comes before any
/// word, `firstBox` is its index among the inline boxes instead.
({TextSpan blanked, double widest, double first, int? firstBox})
isolatedSegments(
  TextSpan text,
  List<int> offsets,
  ClusterAdvances advances, {
  bool firstWord = false,
}) {
  var offset = 0;
  var next = 0; // The index in [offsets] of the next break to reach.
  var widest = 0.0;
  // The open segment: its start, width and whether a break of [offsets]
  // opened it.
  var start = 0;
  var width = 0.0;
  var opened = false;
  var empty = true;
  double? first;
  int? firstBox;
  var boxes = 0;
  final blank = <int>[]; // Start and end of each blanked range.

  void close(int end, {required bool byBreak}) {
    final isFirst = firstWord && first == null;
    if (!empty && (opened || byBreak || isFirst)) {
      if (isFirst) {
        first = width;
      } else if (width > widest) {
        widest = width;
      }
      if (blank.isNotEmpty && blank.last == start) {
        // Adjacent isolated segments blank as one range.
        blank.last = end;
      } else {
        blank
          ..add(start)
          ..add(end);
      }
    }
    empty = true;
    width = 0;
  }

  void visit(InlineSpan span, TextStyle inherited) {
    if (span is! TextSpan) {
      close(offset, byBreak: false);
      if (firstWord &&
          first == null &&
          offset > 0 &&
          span is! InlineSpacerSpan) {
        firstBox = boxes;
        first = 0;
      }
      boxes++;
      offset++;
      opened = false;
      return;
    }
    final style = span.style == null ? inherited : inherited.merge(span.style);
    final run = span.text;
    if (run != null && run.isNotEmpty) {
      final measure = advances.forStyle(style);
      final base = offset;
      measure.forEachCluster(run, (clusterStart, clusterEnd, advance) {
        final position = base + clusterStart;
        while (next < offsets.length && offsets[next] < position) {
          next++;
        }
        if (next < offsets.length && offsets[next] == position) {
          close(position, byBreak: true);
          start = position;
          opened = true;
        }
        final unit = run.codeUnitAt(clusterStart);
        if (clusterEnd - clusterStart == 1 &&
            (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d)) {
          // White space: a break opportunity of its own, in no segment.
          close(position, byBreak: false);
          opened = false;
          start = position + 1;
          return;
        }
        if (empty) {
          start = position;
          empty = false;
        }
        width += advance;
        // The first word also ends where the engine breaks a word.
        if (firstWord &&
            first == null &&
            lineBreaksAfter(run.substring(clusterStart, clusterEnd))) {
          close(base + clusterEnd, byBreak: false);
          start = base + clusterEnd;
          opened = false;
        }
      });
      offset += run.length;
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  visit(text, const TextStyle());
  close(offset, byBreak: false);
  return (
    blanked: blank.isEmpty ? text : _blank(text, blank),
    widest: widest,
    first: first ?? 0,
    firstBox: firstBox,
  );
}

/// [root] with each range of [ranges] (start and end pairs, in order)
/// replaced by one space. The text gets shorter: only its min-content
/// width is measured, which does not depend on offsets.
TextSpan _blank(TextSpan root, List<int> ranges) {
  var offset = 0;
  var index = 0;
  InlineSpan visit(InlineSpan span) {
    if (index >= ranges.length) return span;
    if (span is! TextSpan) {
      offset++;
      return span;
    }
    final text = span.text;
    String? replacement;
    if (text != null && text.isNotEmpty) {
      final end = offset + text.length;
      if (ranges[index] < end) {
        final buffer = StringBuffer();
        var from = 0;
        while (index < ranges.length && ranges[index] < end) {
          final rangeStart = math.max(ranges[index], offset) - offset;
          final rangeEnd = math.min(ranges[index + 1], end) - offset;
          buffer
            ..write(text.substring(from, rangeStart))
            ..write(' ');
          from = rangeEnd;
          // A range that goes on in the next span is finished there.
          if (ranges[index + 1] > end) break;
          index += 2;
        }
        buffer.write(text.substring(from));
        replacement = buffer.toString();
      }
      offset = end;
    }
    final children = span.children?.map(visit).toList(growable: false);
    if (replacement == null && children == null) return span;
    return copyTextSpan(span, text: replacement, children: children);
  }

  return visit(root) as TextSpan;
}

/// Tokens at least this long that look like links are breakable for the
/// fit-to-width and adaptive measurements (see [longTokenBreaks]).
const longTokenMinLength = 20;

final _token = RegExp('[^\\s\\u00a0]{$longTokenMinLength,}');
final _linkLike = RegExp(r'://|^www\.|[/?=&#%]');

// Letters with the punctuation around them, or a number: these are read as
// they are, however long.
final _wordOrNumber = RegExp(
  r'''^(?:[\p{L}\p{M}\p{Pd}\p{Pi}\p{Pf}\p{Ps}\p{Pe}.,:;!?'"]+'''
  r'''|[\p{N}\p{Sc}\p{Pd}\p{Ps}\p{Pe}.,:'+%]+)$''',
  unicode: true,
);

/// Whether [token] may break anywhere when it does not fit: a long one that
/// is a link or, without [linksOnly], neither a word nor a number (a hash,
/// an identifier, an email address).
bool isBreakableToken(String token, {bool linksOnly = false}) =>
    token.length >= longTokenMinLength &&
    (_linkLike.hasMatch(token) || !linksOnly && !_wordOrNumber.hasMatch(token));

/// Min-content break offsets inside long link-like tokens of [text] (URLs,
/// tracking links, long query strings): every cluster boundary of such a
/// token, as `overflow-wrap: break-word` measures it. Without [linksOnly]
/// the other tokens of [isBreakableToken] count too.
///
/// Offsets count code units with one unit per [WidgetSpan], the scheme of
/// [ParagraphWrap.minContentBreaks].
List<int> longTokenBreaks(TextSpan text, {bool linksOnly = true}) {
  final plain = text.toPlainText(
    includeSemanticsLabels: false,
    includePlaceholders: true,
  );
  if (plain.length < longTokenMinLength) return const [];
  final breaks = <int>[];
  for (final match in _token.allMatches(plain)) {
    final token = match.group(0)!;
    if (!isBreakableToken(token, linksOnly: linksOnly)) continue;
    var offset = match.start;
    var first = true;
    for (final cluster in token.characters) {
      if (!first) breaks.add(offset);
      first = false;
      offset += cluster.length;
    }
  }
  return breaks;
}

/// The sorted union of two sorted break lists.
List<int> mergeBreaks(List<int> a, List<int> b) {
  if (b.isEmpty) return a;
  if (a.isEmpty) return b;
  return {...a, ...b}.toList()..sort();
}
