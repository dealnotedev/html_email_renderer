import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show EdgeInsets, Size;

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
  /// The overflow strategy needs to measure the whole message.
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
    this.fitOverflow = EdgeInsets.zero,
    this.naturalWidth,
    this.limitsApplied = const {},
    this.tableGridSlotsUsed = 0,
    this.limitException,
    this.error,
    this.unsupportedFeatures = const [],
    this.nodeCount = 0,
    this.colorDecision,
    this.images,
    this.chunkCount,
    this.failedChunkIndices = const {},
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

  /// Horizontal overflow left after `HtmlOverflowStrategy.fitToWidth`
  /// scales the message, in logical pixels before zoom. The left and right
  /// values refer to the document's original alignment. Their sum is the
  /// distance the reader can pan. Zero for other overflow strategies.
  final EdgeInsets fitOverflow;

  /// The width the content needs, under `HtmlOverflowStrategy.fitToWidth`
  /// and `HtmlOverflowStrategy.horizontalScroll`; null under
  /// `HtmlOverflowStrategy.clip` and `HtmlOverflowStrategy.scrollableBlocks`
  /// (whose wide blocks scroll on their own inside the view's width).
  final double? naturalWidth;

  /// The content limits that changed the rendering:
  /// [HtmlContentLimit.domDepth] (nesting flattened while parsing),
  /// [HtmlContentLimit.selectorBudget] (rendered with the rules matched so
  /// far, or without author CSS), [HtmlContentLimit.boxNesting] (boxes
  /// rendered flat), [HtmlContentLimit.layoutNesting] (containers
  /// rendered as block flow) and [HtmlContentLimit.tableGridSlots]
  /// (table rows stacked to stay within the grid limits).
  final Set<HtmlContentLimit> limitsApplied;

  /// Slots charged to table grids in this build. A sliver counts tables
  /// as it builds their chunks, including chunks built ahead of scrolling.
  /// Tables shown as stacked rows do not consume slots.
  final int tableGridSlotsUsed;

  /// The parse-limit rejection, or the selector-budget exception.
  final HtmlContentLimitException? limitException;

  /// The exception that made the message fail.
  final Object? error;

  /// Ignored stylesheet features and removed elements from
  /// `HtmlDocumentFacts.unsupportedFeatures`, plus ignored declarations in
  /// the sanitized body's `style` attributes, including offscreen chunks.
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

  /// Zero-based indices of chunks that needed a fallback in this sliver
  /// layout. The set grows as more chunks are visited. A fresh plan starts
  /// with an empty set. Indices are local to the plan.
  final Set<int> failedChunkIndices;

  /// Whether some chunks needed a fallback while the rest of the message
  /// rendered. [outcome] remains [HtmlRenderOutcome.rendered] in this case.
  /// Unvisited chunks and [limitsApplied] alone do not imply a failure.
  bool get isPartial => failedChunkIndices.isNotEmpty;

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
      other.fitOverflow == fitOverflow &&
      other.naturalWidth == naturalWidth &&
      setEquals(other.limitsApplied, limitsApplied) &&
      other.tableGridSlotsUsed == tableGridSlotsUsed &&
      other.limitException == limitException &&
      other.error == error &&
      listEquals(other.unsupportedFeatures, unsupportedFeatures) &&
      other.nodeCount == nodeCount &&
      other.colorDecision == colorDecision &&
      other.images == images &&
      other.chunkCount == chunkCount &&
      setEquals(other.failedChunkIndices, failedChunkIndices) &&
      other.singleChunkReason == singleChunkReason &&
      other.timings == timings;

  @override
  int get hashCode => Object.hash(
    outcome,
    contentSize,
    layoutWidth,
    fitScale,
    fitOverflow,
    naturalWidth,
    Object.hashAllUnordered(limitsApplied),
    tableGridSlotsUsed,
    limitException,
    error,
    Object.hashAll(unsupportedFeatures),
    nodeCount,
    colorDecision,
    images,
    chunkCount,
    Object.hashAllUnordered(failedChunkIndices),
    singleChunkReason,
    timings,
  );

  @override
  String toString() =>
      'HtmlRenderReport(${outcome.name}'
      '${contentSize == null ? '' : ', size: ${contentSize!.width.toStringAsFixed(1)}×${contentSize!.height.toStringAsFixed(1)}'}'
      '${layoutWidth == null ? '' : ', width: $layoutWidth'}'
      '${fitScale == 1 ? '' : ', scale: ${fitScale.toStringAsFixed(3)}'}'
      '${fitOverflow == EdgeInsets.zero ? '' : ', fit overflow: $fitOverflow'}'
      '${naturalWidth == null ? '' : ', natural width: $naturalWidth'}'
      '${limitsApplied.isEmpty ? '' : ', limits: ${limitsApplied.map((l) => l.name).join('+')}'}'
      '${tableGridSlotsUsed == 0 ? '' : ', table slots: $tableGridSlotsUsed'}'
      '${error == null ? '' : ', error: ${error.runtimeType}'}'
      ', nodes: $nodeCount'
      '${chunkCount == null ? '' : ', chunks: $chunkCount'}'
      '${isPartial ? ', failed chunks: ${failedChunkIndices.length}' : ''}'
      '${singleChunkReason == null ? '' : ' (${singleChunkReason!.name})'}'
      '${images == null ? '' : ', $images'}'
      ', $timings)';
}
