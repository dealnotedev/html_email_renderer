import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Size;

import '../config/html_color_transform.dart';
import '../config/html_image_report.dart';
import '../parsing/html_content_limit.dart';
import '../parsing/html_document_facts.dart';

/// Receives an [HtmlRenderReport] (see `HtmlRenderConfig.onRenderReport`).
typedef HtmlRenderReportCallback = void Function(HtmlRenderReport report);

/// How a message ended up on screen.
enum HtmlRenderOutcome {
  /// The message was rendered.
  rendered,

  /// A parse limit rejected the message; the view shows
  /// `HtmlRenderConfig.contentLimitBuilder` or the content-limit notice.
  rejected,

  /// An exception prevented rendering; the view shows
  /// `HtmlRenderConfig.errorBuilder` or the message's plain text.
  failed,
}

/// Why a sliver laid out its message as a single chunk.
enum HtmlSingleChunkReason {
  /// The overflow strategy needs to measure the whole message, or the body
  /// has a fixed width that does not fit the view and scrolls as a whole.
  overflow,

  /// Calculating the fallback side padding needs the laid-out content.
  fallbackPadding,

  /// The document has no root block that can be split.
  notAFrame,

  /// The document uses floats.
  floats,

  /// The document uses positioned elements.
  positioned,

  /// Negative vertical margins may move a box over a neighbouring chunk.
  negativeMargin,

  /// The selector budget was reached while planning the chunks.
  selectorBudget,

  /// Fewer than two pieces of content can be laid out separately.
  tooSmall,
}

/// What a piece of [HtmlRenderReport.wideContent] is.
enum HtmlWideContentKind {
  /// A table whose columns do not fit, even with every cell as narrow as
  /// its longest word.
  table,

  /// Preformatted text: a `<pre>` or `white-space: pre` line.
  preformatted,

  /// Any other content: a block with a fixed width, a `nowrap` line, a row
  /// of flex items.
  block,
}

/// A piece of a message that is wider than the space it has
/// ([HtmlRenderReport.wideContent]).
@immutable
class HtmlWideContent {
  /// Describes content that needs [naturalWidth] px and has
  /// [availableWidth] px.
  const HtmlWideContent({
    required this.kind,
    required this.naturalWidth,
    required this.availableWidth,
  });

  /// What the content is.
  final HtmlWideContentKind kind;

  /// The width the content needs to show whole, in logical pixels.
  final double naturalWidth;

  /// The width it has in the message.
  final double availableWidth;

  @override
  bool operator ==(Object other) =>
      other is HtmlWideContent &&
      other.kind == kind &&
      other.naturalWidth == naturalWidth &&
      other.availableWidth == availableWidth;

  @override
  int get hashCode => Object.hash(kind, naturalWidth, availableWidth);

  @override
  String toString() =>
      'HtmlWideContent(${kind.name}, '
      '${naturalWidth.toStringAsFixed(1)} of '
      '${availableWidth.toStringAsFixed(1)})';
}

/// Where the time of one message build went.
@immutable
class HtmlRenderTimings {
  /// Creates timings.
  const HtmlRenderTimings({
    this.parse = Duration.zero,
    this.build = Duration.zero,
    this.layout = Duration.zero,
  });

  /// Parsing and sanitizing the HTML (zero for `HtmlEmailView.document`,
  /// which renders an already parsed message).
  final Duration parse;

  /// Resolving styles and building the widget tree, including the retry
  /// without author CSS after an exhausted selector budget.
  final Duration build;

  /// The first layout of that build.
  final Duration layout;

  @override
  bool operator ==(Object other) =>
      other is HtmlRenderTimings &&
      other.parse == parse &&
      other.build == build &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(parse, build, layout);

  @override
  String toString() =>
      'HtmlRenderTimings(parse: ${parse.inMicroseconds} µs, '
      'build: ${build.inMicroseconds} µs, '
      'layout: ${layout.inMicroseconds} µs)';
}

/// What the view did with a message: whether it rendered, its laid-out
/// size, the limits that changed it, its colour decision, its images and
/// timings.
///
/// Delivered to `HtmlRenderConfig.onRenderReport` after the frame that
/// shows the result, so the host may call `setState`.
@immutable
class HtmlRenderReport {
  /// Creates a report.
  const HtmlRenderReport({
    required this.outcome,
    this.contentSize,
    this.layoutWidth,
    this.fitScale = 1,
    this.naturalWidth,
    this.wideContent = const [],
    this.limitsApplied = const {},
    this.limitException,
    this.error,
    this.unsupportedFeatures = const [],
    this.nodeCount = 0,
    this.colorDecision,
    this.images,
    this.chunkCount,
    this.singleChunkReason,
    this.timings = const HtmlRenderTimings(),
  });

  /// Whether the message was rendered, rejected or failed.
  final HtmlRenderOutcome outcome;

  /// The laid-out size of the message, after `fitToWidth` scaling and
  /// before pinch zoom, without the fallback padding; null unless
  /// [outcome] is [HtmlRenderOutcome.rendered].
  final Size? contentSize;

  /// The width the message was laid out at (under an unbounded width, the
  /// fallback width the view chose); null unless rendered.
  final double? layoutWidth;

  /// The scale `HtmlOverflowStrategy.fitToWidth` applied (1 when the
  /// message fits, and under the other strategies).
  final double fitScale;

  /// The width the content needs, under `HtmlOverflowStrategy.fitToWidth`
  /// and `HtmlOverflowStrategy.horizontalScroll`; null under
  /// `HtmlOverflowStrategy.adaptive`, `HtmlOverflowStrategy.clip` and
  /// `HtmlOverflowStrategy.scrollableBlocks`, which lay the message out at
  /// the view's width: see [wideContent].
  final double? naturalWidth;

  /// The content that is wider than the space it has, in document order, at
  /// most [maxWideContent] pieces.
  ///
  /// Under `HtmlOverflowStrategy.adaptive` and
  /// `HtmlOverflowStrategy.scrollableBlocks` these are the blocks that scroll
  /// sideways on their own, and what the view still cuts off. Under
  /// `HtmlOverflowStrategy.clip` it is what the view cuts off, and tables
  /// narrowed until their words break: a host can offer the reader another
  /// strategy when the list is not empty. Always empty under
  /// `HtmlOverflowStrategy.fitToWidth` and
  /// `HtmlOverflowStrategy.horizontalScroll`, which report [naturalWidth].
  ///
  /// A split sliver lays its chunks out as the reader reaches them, so the
  /// list grows, and a new report follows, when one of them holds wide
  /// content.
  final List<HtmlWideContent> wideContent;

  /// The most pieces [wideContent] holds.
  static const int maxWideContent = 20;

  /// The content limits that changed the rendering:
  /// [HtmlContentLimit.domDepth] (nesting flattened while parsing),
  /// [HtmlContentLimit.selectorBudget] (rendered with the rules matched so
  /// far, or without author CSS), [HtmlContentLimit.boxNesting] (boxes
  /// rendered flat) and [HtmlContentLimit.layoutNesting] (containers
  /// rendered as block flow).
  final Set<HtmlContentLimit> limitsApplied;

  /// The parse-limit rejection, or the selector-budget exception.
  final HtmlContentLimitException? limitException;

  /// The exception that made the message fail.
  final Object? error;

  /// What the renderer ignores in the message's stylesheet and which
  /// elements the sanitizer removed (`HtmlDocumentFacts.unsupportedFeatures`).
  final List<HtmlUnsupportedFeature> unsupportedFeatures;

  /// The number of nodes of the parsed message (0 when it was not parsed).
  final int nodeCount;

  /// The colour presentation, as `HtmlRenderConfig.onColorDecision`
  /// receives it; null unless rendered.
  final HtmlEmailColorDecision? colorDecision;

  /// The message's images (blocked images and backgrounds, trackers,
  /// blocked hosts, missing attachments, loading state, decoded bytes) as
  /// they were when the report was made; null unless rendered.
  ///
  /// Images keep loading after the first layout, so their loading state
  /// here is a snapshot: `HtmlRenderConfig.onImageReport` follows every
  /// change.
  final HtmlImageReport? images;

  /// The number of planned chunks for a rendered sliver. Null for a box view
  /// or when rendering failed.
  final int? chunkCount;

  /// Why a rendered sliver uses one chunk. Null for a split or box view.
  final HtmlSingleChunkReason? singleChunkReason;

  /// Where the time went.
  final HtmlRenderTimings timings;

  @override
  bool operator ==(Object other) =>
      other is HtmlRenderReport &&
      other.outcome == outcome &&
      other.contentSize == contentSize &&
      other.layoutWidth == layoutWidth &&
      other.fitScale == fitScale &&
      other.naturalWidth == naturalWidth &&
      listEquals(other.wideContent, wideContent) &&
      setEquals(other.limitsApplied, limitsApplied) &&
      other.limitException == limitException &&
      other.error == error &&
      listEquals(other.unsupportedFeatures, unsupportedFeatures) &&
      other.nodeCount == nodeCount &&
      other.colorDecision == colorDecision &&
      other.images == images &&
      other.chunkCount == chunkCount &&
      other.singleChunkReason == singleChunkReason &&
      other.timings == timings;

  @override
  int get hashCode => Object.hash(
    outcome,
    contentSize,
    layoutWidth,
    fitScale,
    naturalWidth,
    Object.hashAll(wideContent),
    Object.hashAllUnordered(limitsApplied),
    limitException,
    error,
    Object.hashAll(unsupportedFeatures),
    nodeCount,
    colorDecision,
    images,
    chunkCount,
    singleChunkReason,
    timings,
  );

  @override
  String toString() =>
      'HtmlRenderReport(${outcome.name}'
      '${contentSize == null ? '' : ', size: ${contentSize!.width.toStringAsFixed(1)}×${contentSize!.height.toStringAsFixed(1)}'}'
      '${layoutWidth == null ? '' : ', width: $layoutWidth'}'
      '${fitScale == 1 ? '' : ', scale: ${fitScale.toStringAsFixed(3)}'}'
      '${naturalWidth == null ? '' : ', natural width: $naturalWidth'}'
      '${wideContent.isEmpty ? '' : ', wide: $wideContent'}'
      '${limitsApplied.isEmpty ? '' : ', limits: ${limitsApplied.map((l) => l.name).join('+')}'}'
      '${error == null ? '' : ', error: ${error.runtimeType}'}'
      ', nodes: $nodeCount'
      '${chunkCount == null ? '' : ', chunks: $chunkCount'}'
      '${singleChunkReason == null ? '' : ' (${singleChunkReason!.name})'}'
      '${images == null ? '' : ', $images'}'
      ', $timings)';
}
