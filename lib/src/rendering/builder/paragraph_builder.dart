import 'package:flutter/widgets.dart';

import '../../accessibility/paragraph_semantics.dart';
import '../../analysis/html_render_report.dart' show HtmlWideContentKind;
import '../../config/html_render_config.dart' show HtmlOverflowStrategy;
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../../css/css_length.dart';
import '../layout/block_overflow_scroll.dart';
import '../layout/inline_box_fragments.dart';
import '../layout/inline_text_indent.dart';
import '../layout/inline_text_scale.dart';
import '../layout/inline_vertical_align.dart';
import '../link_detector.dart' show stripInvisibleBreaks;
import '../link_gestures.dart';
import '../layout/paragraph_min_width.dart';
import '../layout/final_line_break_trim.dart';
import '../layout/shifted_text.dart';
import '../layout/tab_stops.dart';
import '../text_wrapping.dart';
import 'build_session.dart';
import 'predicates.dart';
import 'text_style_application.dart';
import 'whitespace.dart';

/// Turns the runs of inline results of one block into rich-text paragraphs.
///
/// One assembler serves one block's flow: it holds what every paragraph of
/// that block shares (the base text style, white-space mode and overflow).
class ParagraphAssembler {
  ParagraphAssembler(
    this.session,
    this.containerStyle, {
    required this.textWidthBasis,
  }) : baseStyle = paragraphBaseStyle(containerStyle),
       preserveWhitespace = containerStyle.preservesWhitespace,
       ellipsized =
           containerStyle.preventsWrapping &&
           containerStyle.overflowHidden == true &&
           containerStyle.textOverflow == 'ellipsis',
       lineClamp = containerStyle.flexbox?.lineClamp ?? session.lineClamp;

  final BuildSession session;

  /// The style of the block the paragraphs are laid out in.
  final HtmlStyle containerStyle;

  /// How a paragraph measures its width (see [Text.textWidthBasis]).
  final TextWidthBasis textWidthBasis;

  /// The paragraph's base text style.
  final TextStyle baseStyle;

  /// `white-space:pre`/`pre-wrap`: no trimming or collapsing at edges.
  final bool preserveWhitespace;

  /// `white-space:nowrap; overflow:hidden; text-overflow:ellipsis`.
  final bool ellipsized;

  /// The number of lines a `-webkit-line-clamp` box shows of the text run
  /// it holds, the last one ending in an ellipsis; null without a clamp.
  final int? lineClamp;

  /// Whether the next line box is the block's first, which `text-indent`
  /// indents.
  bool _firstLine = true;

  /// Tells the assembler that a block (or a row of columns) was placed in
  /// the flow: the paragraphs after it do not start the block's first line.
  void noteBlock() => _firstLine = false;

  /// The widget for one run of inline results, or null when the run creates
  /// no line box (it is empty or only collapsible white space).
  Widget? build(List<InlineResult> buffer) {
    final paragraph = _build(buffer);
    // Inline fragment targets are recorded as their paragraph.
    session.fragmentTargets?.paragraphBuilt(buffer, paragraph);
    return paragraph;
  }

  /// Whether the paragraph built last may hold a line that cannot be broken
  /// and does not fit a phone ([_mayBeWide]).
  bool _wide = false;

  /// [paragraph], the one [build] returned last, scrolling on its own when
  /// a line of it does not fit (`HtmlOverflowStrategy.adaptive`): a `<pre>`
  /// or `nowrap` line, a `nowrap` run, a large word. Unchanged when all its
  /// lines are sure to fit.
  Widget scrollable(Widget paragraph) => scroller?.call(paragraph) ?? paragraph;

  /// What [scrollable] puts around the paragraph [build] returned last (or
  /// a run of its lines beside floats); null when all its lines are sure to
  /// fit.
  Widget Function(Widget lines)? get scroller {
    if (!_wide) return null;
    final message = session.messageEpoch;
    final preformatted = _preformatted;
    final textDirection = containerStyle.textDirection;
    return (lines) => HtmlBlockScroller.adaptive(
      message: message,
      kind: preformatted
          ? HtmlWideContentKind.preformatted
          : HtmlWideContentKind.block,
      yields: preformatted,
      textDirection: textDirection,
      child: lines,
    );
  }

  bool get _preformatted => containerStyle.whiteSpace == CssWhiteSpace.pre;

  /// Whether a line of [span] may be wider than [_narrowestLine]: a run
  /// without a break opportunity, or with [wraps] false a whole line. An
  /// estimate from the number of characters and their font size, on the
  /// high side: a scroller around a paragraph that fits changes nothing.
  static bool _mayBeWide(
    InlineSpan span,
    double fontSize,
    TextScaler scaler, {
    required bool wraps,
  }) {
    final run = StringBuffer();
    var width = 0.0;
    // Long tokens such as URLs break in a paragraph that wraps.
    bool endsWide() {
      final wide =
          width > _narrowestLine &&
          !(wraps && isBreakableToken(run.toString()));
      width = 0;
      run.clear();
      return wide;
    }

    bool add(String text, double fontSize) {
      final advance = scaler.scale(fontSize) * _wideAdvance;
      for (var i = 0; i < text.length; i++) {
        final unit = text.codeUnitAt(i);
        final breaks = switch (unit) {
          0x0a => true,
          0x20 || 0x09 || 0x2d || 0x200b => wraps,
          // Ideographs break anywhere.
          _ => wraps && unit >= 0x2e80,
        };
        if (breaks) {
          if (endsWide()) return true;
        } else {
          width += advance;
          if (wraps) run.writeCharCode(unit);
        }
      }
      return false;
    }

    bool visit(InlineSpan span, double fontSize) {
      if (span is TextFragmentSpan) {
        if (wraps && endsWide()) return true;
        width += span.label.length * scaler.scale(fontSize) * _wideAdvance;
        return wraps && endsWide();
      }
      if (span is! TextSpan) {
        // Boxes in a line that does not wrap (a row of inline-block links)
        // add up, whatever their widths.
        return !wraps || endsWide() || isTextFragmentBox(span);
      }
      // Text that breaks anywhere is never too wide.
      if (span is WrappingTextSpan && span.wrapping != null) return endsWide();
      final size = span.style?.fontSize ?? fontSize;
      if (span.text case final text? when add(text, size)) return true;
      return span.children?.any((child) => visit(child, size)) ?? false;
    }

    return visit(span, fontSize) || endsWide();
  }

  /// The narrowest line worth a scroller, and the advance [_mayBeWide]
  /// takes for a character, in em.
  static const double _narrowestLine = 160;
  static const double _wideAdvance = 0.65;

  Widget? _build(List<InlineResult> buffer) {
    final preserveWs = preserveWhitespace;
    _wide = false;
    // Generic inline elements are represented by nested TextSpans. An empty
    // formatting node such as `<em></em>` therefore still reaches this
    // buffer even though it has no text or replaced content. If it precedes
    // a block, emitting Text.rich for that span creates a phantom line box
    // (notably above email CTA links). Browsers generate no line box for
    // such structurally empty inline runs, so discard them before trimming
    // boundary whitespace. WidgetSpans remain meaningful even when their
    // child has no text (images and sized inline-blocks use them).
    final meaningful = buffer
        .where((result) => hasInlineContent(result.span))
        .map((result) {
          final span = _withBreakMetrics(result.span, baseStyle, baseStyle);
          return identical(span, result.span)
              ? result
              : InlineResult(span, isWhitespaceOnly: result.isWhitespaceOnly);
        })
        .toList();
    final plain = meaningful.map((r) => r.span.toPlainText()).join();
    // Only ASCII white space collapses: a line of no-break or ideographic
    // spaces next to a `<br>` is a line of text.
    if (!preserveWs &&
        plain.contains('\n') &&
        isCollapsibleWhitespaceOnly(plain)) {
      // A BR-only block creates one empty CSS line per break. Flutter's
      // empty rich paragraph can combine fallback metrics with the strut,
      // so measure a normal line and reserve its space without extra text,
      // at the text scale of where it is placed (like its text would be).
      _firstLine = false;
      return _BlankLines(
        lines: '\n'.allMatches(plain).length,
        containerStyle: containerStyle,
        baseStyle: baseStyle,
      );
    }
    final trimmed = trimWhitespace(meaningful);
    if (trimmed.isEmpty) return null;
    var spans = [for (final r in trimmed) r.span];
    final hasInlineWidget = spans.any(hasInlineWidgetWithHeight);
    // Text with a size of its own in a `font-size:0` block (the name beside
    // a social icon) has the line height and letter spacing of its own
    // style, not those of the collapsed line or of the app's theme.
    final showsText =
        containerStyle.resolvedFontSize <= 0 &&
        !hasInlineWidget &&
        spans.any((span) => _showsText(span, 0));
    final textStyle = showsText
        ? const TextStyle(inherit: false, fontSize: 1)
        : baseStyle;
    // CSS splits a line height's leading evenly above and below the text
    // of every line, also of a line holding an inline box (an image, an
    // inline-block), whose strut keeps that half-leading below the
    // baseline: the gap under an inline image (Chrome: a 20px image alone
    // in a line of 1.35 x 14px text is 25.9px tall). The text engine
    // applies the leading once more around a line holding only inline
    // boxes, so a silent zero-width space follows each box: every line
    // then has text of its own, and the line may break after the box as
    // Chrome's does (before a full stop too). In quirks mode a line of
    // only boxes has no strut and takes the boxes' height: such paragraphs
    // keep the proportional leading, which adds nothing below them.
    // A `font-size:0` block (an image-only button) has no leading to
    // apply: its boxes need no text beside them.
    final atomicBoxes = spans.any(_hasAtomicInlineBox);
    final quirkBoxes = atomicBoxes && session.lineHeightQuirk;
    final distribution = quirkBoxes
        ? TextLeadingDistribution.proportional
        : TextLeadingDistribution.even;
    if (atomicBoxes && !quirkBoxes && containerStyle.resolvedFontSize > 0) {
      spans = _withTextAfterBoxes(spans);
    }
    final uniformText = spans.every(
      (span) => hasUniformTextMetrics(span, textStyle, textStyle),
    );
    // Drop collapsible whitespace at the very start/end of the line, the way
    // CSS strips it at a block's edges. Without this a source-indented run
    // like `<td>\n  •</td>` keeps a leading space before the bullet, which
    // in a narrow cell wraps the bullet onto a second line. Skipped under
    // `white-space:pre*`, and a non-breaking space is never stripped.
    if (!preserveWs) {
      collapseAdjacentSpaces(spans);
      spans[0] = trimSpanWhitespace(
        spans.first,
        start: true,
        preserveNewlines: containerStyle.preservesNewlines,
      );
    }
    // The start edge of a padded or bordered inline box breaks the line
    // only where the text before it may break.
    resolveInlineEdgeBreaks(spans);
    // `text-indent` of the block's first line (and, with `each-line`, of
    // the line after each forced break).
    final indent = _firstLine ? containerStyle.textIndent : null;
    _firstLine = false;
    var indentFirstLine = false;
    final indented = indent != null && !indent.isZero;
    if (indented) {
      final positive = indent.length.value > 0;
      if (positive && !indent.hanging) {
        InlineSpan spacer() => InlineSpacerSpan(
          child: SelfScaledInlineBox(
            child: TextIndentSpacer(length: indent.length),
          ),
        );
        if (indent.eachLine) indentAfterLineFeeds(spans, spacer);
        spans.insert(0, spacer());
      } else if (positive || !indent.hanging) {
        // The moved lines start before the paragraph's start edge.
        InlineSpan overhang() =>
            TextIndentOverhangSpan(indent.length, hanging: indent.hanging);
        if (indent.eachLine) indentAfterLineFeeds(spans, overhang);
        spans.insert(0, overhang());
        indentFirstLine = true;
      }
    }
    // Preserved tabs advance to the next tab stop (TabStops); Flutter
    // would draw each as one space.
    final tabs = preserveWs && plain.contains('\t');
    if (tabs && !_startsAtLeftEdge) {
      // The text engine aligns a line without a part of the letter spacing
      // of its first character, which would put the text after a tab that
      // starts the line outside the paragraph: another character does.
      indentAfterLineFeeds(spans, () => plainJoiner);
      spans.insert(0, plainJoiner);
    }
    // Flutter can reuse the preceding line's metrics for an empty last
    // line, doubling the height of a tall inline image. Lay out the blank
    // lines independently. The first break terminates the content line.
    final tail = hasInlineWidget && !ellipsized && plain.contains('\n')
        ? detachTrailingBreaks(TextSpan(children: spans), preserveWs)
        : null;
    final breakCount = tail?.breakCount ?? 0;
    if (!preserveWs && breakCount == 0) {
      spans[spans.length - 1] = trimSpanWhitespace(spans.last, start: false);
    }
    final source = breakCount > 0 ? tail!.content : TextSpan(children: spans);
    // Authored `word-break`/`overflow-wrap` breaks also count for
    // fit-to-width: one long breakable URL must not shrink the message.
    final wrapping = containerStyle.preventsWrapping
        ? null
        : ParagraphWrap(source);
    // Text the author cuts off is not brought back, and a line of no-break
    // spaces (which keeps other clients from narrowing a newsletter) shows
    // nothing.
    _wide =
        session.adaptiveOverflow &&
        containerStyle.overflowHidden != true &&
        lineClamp == null &&
        stripInvisibleBreaks(plain).trim().isNotEmpty &&
        _mayBeWide(
          source,
          containerStyle.resolvedFontSize,
          session.textScaler,
          wraps: !containerStyle.preventsWrapping,
        );
    Widget paragraph = Text.rich(
      wrapping?.text ?? source,
      textWidthBasis: textWidthBasis,
      textAlign: containerStyle.effectiveTextAlign ?? TextAlign.start,
      textDirection: containerStyle.textDirection,
      softWrap: !containerStyle.preventsWrapping,
      maxLines: ellipsized ? 1 : lineClamp,
      // A `white-space:nowrap` run wider than its line overflows the line,
      // drawn whole as in Chrome; the view's overflow strategy decides what
      // shows outside the message.
      overflow: ellipsized || lineClamp != null
          ? TextOverflow.ellipsis
          : containerStyle.preventsWrapping || spans.any(_hasTextFragmentBox)
          ? TextOverflow.visible
          : null,
      // Uniform text already carries this line-height. A duplicate strut
      // can add a rounded pixel when a fallback emoji supplies metrics.
      // Keep the CSS floor for smaller/different inline runs and widgets.
      // In (limited-)quirks mode the block's strut only counts on lines
      // with the block's direct text, and such text already carries the
      // same metrics; lines of spans or images take their own height.
      strutStyle: uniformText || session.lineHeightQuirk
          ? null
          : strutFor(containerStyle, distribution),
      textHeightBehavior: TextHeightBehavior(leadingDistribution: distribution),
      style: textStyle,
    );
    paragraph = HtmlParagraphSemantics.wrap(
      wrapping?.text ?? source,
      paragraph,
    );
    // Text that `vertical-align` moves off the baseline is drawn shifted.
    if (spans.any(hasShiftedText)) {
      paragraph = ShiftedTextOverlay(child: paragraph);
    }
    // Preserved white space keeps the text's final forced break (a `<br>`
    // ending the block, `<div><br></div>`, a final line feed), which
    // copies as one, but the empty line after it is not laid out: a block
    // ends with its last line of text, as in a browser.
    if (preserveWs &&
        breakCount == 0 &&
        source.toPlainText(includeSemanticsLabels: false).endsWith('\n')) {
      paragraph = FinalLineBreakTrim(child: paragraph);
    }
    // Boxes aligned with the line box (`vertical-align: top | bottom`).
    if (spans.any(_hasLineRelativeBox)) {
      paragraph = CssLineRelativeBoxes(child: paragraph);
    }
    // Padded, bordered or tinted inline boxes drawn behind their fragments.
    if (spans.any(hasInlineBoxes)) {
      paragraph = InlineBoxDecorations(child: paragraph);
    }
    if (indentFirstLine) {
      // A negative indent moves the first line towards the start edge;
      // `hanging` indents the other lines instead.
      paragraph = TextIndent(
        firstLine: indent!.hanging ? CssLength.zero : indent.length,
        otherLines: indent.hanging ? indent.length : CssLength.zero,
        textDirection: containerStyle.textDirection ?? TextDirection.ltr,
        child: paragraph,
      );
    }
    if (tabs) {
      paragraph = TabStops(
        tabSize: containerStyle.tabSize,
        style: textStyle,
        child: paragraph,
      );
    }
    final zeroWhitespaceLine =
        (plain.trim().isEmpty &&
            (containerStyle.lineHeightPx == 0 ||
                containerStyle.lineHeight == 0)) ||
        // `font-size:0` text (a hidden preheader) has no height in Chrome;
        // inline images still size the line of a `font-size:0` button.
        (containerStyle.resolvedFontSize <= 0 &&
            !hasInlineWidget &&
            !showsText);
    // `<wbr>` (U+200B) is a break opportunity, not text: browsers copy
    // nothing for it, so keep it out of the clipboard as well.
    if (wrapping?.hasVisualBreaks == true || _copiesSoftBreak(source)) {
      paragraph = SoftBreakSelection(child: paragraph);
    }
    var minContentBreaks = wrapping?.minContentBreaks ?? const <int>[];
    if (session.config.overflow == HtmlOverflowStrategy.fitToWidth &&
        wrapping != null) {
      // Measure long link-like tokens as `overflow-wrap: break-word`
      // (Apple Mail's default) for the fit decision; the engine already
      // breaks an overlong word when it paints.
      minContentBreaks = mergeBreaks(
        minContentBreaks,
        longTokenBreaks(wrapping.text),
      );
    }
    // With one line (`-webkit-line-clamp:1`) the text engine reports the
    // whole line as the min-content width; the clamp does not change it.
    final clampedToOneLine = lineClamp == 1 && !ellipsized;
    // The first word of an indented line counts with its indentation (with
    // tab stops, TabStops measures the paragraph).
    final countsIndent = indented && !tabs;
    if (containerStyle.preventsWrapping ||
        minContentBreaks.isNotEmpty ||
        clampedToOneLine ||
        countsIndent) {
      paragraph = ParagraphMinWidth(
        breaks: minContentBreaks,
        wraps: !containerStyle.preventsWrapping,
        indent: countsIndent ? indent : null,
        preformatted: _preformatted,
        child: paragraph,
      );
    }
    if (breakCount > 1) {
      paragraph = _withBlankLines(
        paragraph,
        breakCount - 1,
        containerStyle,
        textStyle,
      );
    }
    // A paragraph of text with nowrap runs kept as boxes of text reads as
    // one line, the runs in place, as its text does in Chrome.
    if (spans.any(_hasTextFragmentBox) &&
        !HtmlParagraphSemantics.needsHtmlSemantics(source)) {
      final label = textFragmentLabel(spans);
      if (label != null) {
        paragraph = Semantics(
          label: label,
          excludeSemantics: true,
          child: paragraph,
        );
      }
    }
    // Preserve the intrinsic width of a nonbreaking-space sizing hack,
    // while respecting its zero CSS line box. No visible glyph is clipped.
    return zeroWhitespaceLine
        ? SizedBox(height: 0, child: paragraph)
        : paragraph;
  }

  /// Whether a run of [span] has a font size of its own above zero.
  static bool _showsText(InlineSpan span, double inherited) {
    if (span is! TextSpan) return false;
    final size = span.style?.fontSize ?? inherited;
    return size > 0 && (span.text?.trim().isNotEmpty ?? false) ||
        (span.children?.any((child) => _showsText(child, size)) ?? false);
  }

  /// Whether the lines of the block's text start at its left edge whatever
  /// their width.
  bool get _startsAtLeftEdge {
    final rtl = containerStyle.textDirection == TextDirection.rtl;
    return switch (containerStyle.effectiveTextAlign ?? TextAlign.start) {
      TextAlign.left => true,
      TextAlign.start || TextAlign.justify => !rtl,
      TextAlign.end => rtl,
      TextAlign.right || TextAlign.center => false,
    };
  }

  /// Whether [span] holds an inline widget with a height of its own other
  /// than a box of text ([isTextFragmentBox]): an image, an inline-block, a
  /// boxed span.
  static bool _hasAtomicInlineBox(InlineSpan span) =>
      (span is WidgetSpan &&
          span is! InlineSpacerSpan &&
          !isTextFragmentBox(span)) ||
      (span is TextSpan && (span.children?.any(_hasAtomicInlineBox) ?? false));

  /// Whether [span] is an atomic inline box ([_hasAtomicInlineBox]) itself.
  static bool _isAtomicInlineBox(InlineSpan span) =>
      span is WidgetSpan &&
      span is! InlineSpacerSpan &&
      !isTextFragmentBox(span);

  /// The text after an atomic inline box: a zero-width space (U+200B)
  /// that screen readers skip and a selection copies as nothing; plain
  /// text trimmed of white space drops it, so a paragraph of only images
  /// still reads as one without text. It gives the line the metrics of
  /// text, and, like the box itself, lets the line break after the box
  /// (Chrome breaks between an image and a word glued to it).
  static const InlineSpan _afterBox = CopyAsTextSpan(
    copyText: '',
    text: '\u200B',
    silent: true,
  );

  /// A forced break has no painted glyph, so Flutter can omit its font
  /// metrics from the line above it. Give styled breaks a silent glyph
  /// with those metrics while leaving their newline in the copied text.
  static InlineSpan _withBreakMetrics(
    InlineSpan span,
    TextStyle inherited,
    TextStyle base,
  ) {
    if (span is! TextSpan) return span;
    final text = span.text;
    final hasBreak = text?.contains('\n') == true;
    if (!hasBreak && (span.children?.isEmpty ?? true)) return span;
    final style = span.style == null ? inherited : inherited.merge(span.style);
    List<InlineSpan>? children;
    if (span.children case final original?) {
      for (var index = 0; index < original.length; index++) {
        final child = _withBreakMetrics(original[index], style, base);
        if (!identical(child, original[index])) {
          (children ??= List.of(original))[index] = child;
        }
      }
    }
    if (text == null ||
        !hasBreak ||
        (style.fontSize == base.fontSize &&
            style.height == base.height &&
            style.fontFamily == base.fontFamily)) {
      return children == null ? span : copyTextSpan(span, children: children);
    }
    final pieces = <InlineSpan>[];
    var start = 0;
    for (final lineFeed in '\n'.allMatches(text)) {
      if (start < lineFeed.start) {
        pieces.add(
          copyTextSpan(
            span,
            text: text.substring(start, lineFeed.start),
            children: const [],
          ),
        );
      }
      pieces.add(
        const CopyAsTextSpan(copyText: '', text: '\u200b', silent: true),
      );
      pieces.add(copyTextSpan(span, text: '\n', children: const []));
      start = lineFeed.end;
    }
    if (start < text.length) {
      pieces.add(
        copyTextSpan(span, text: text.substring(start), children: const []),
      );
    }
    return copyTextSpan(
      span,
      text: '',
      children: [...pieces, ...?(children ?? span.children)],
    );
  }

  /// Whether [span] holds a soft break (U+200B) that a selection would
  /// copy: one outside the spans that copy as other text (the zero-width
  /// space after an inline box copies as nothing already).
  static bool _copiesSoftBreak(InlineSpan span) {
    if (span is CopyAsTextSpan) return false;
    if (span is! TextSpan) return false;
    if (span.text?.contains(softBreak) ?? false) return true;
    return span.children?.any(_copiesSoftBreak) ?? false;
  }

  /// [spans] with [_afterBox] after each atomic inline box in them, at any
  /// depth (a sibling of the box, so the spans around it keep their
  /// shape).
  static List<InlineSpan> _withTextAfterBoxes(List<InlineSpan> spans) {
    List<InlineSpan>? out;
    for (var i = 0; i < spans.length; i++) {
      final span = spans[i];
      InlineSpan replacement = span;
      if (span is TextSpan) {
        final children = span.children;
        if (children != null && children.any(_hasAtomicInlineBox)) {
          replacement = copyTextSpan(
            span,
            children: _withTextAfterBoxes(children),
          );
        }
      }
      final after = _isAtomicInlineBox(span);
      if (out == null && (after || !identical(replacement, span))) {
        out = spans.sublist(0, i);
      }
      if (out != null) {
        out.add(replacement);
        if (after) out.add(_afterBox);
      }
    }
    return out ?? spans;
  }

  /// Whether [span] holds a box of text ([isTextFragmentBox]): an
  /// unbreakable run that may be wider than its line.
  static bool _hasTextFragmentBox(InlineSpan span) =>
      isTextFragmentBox(span) ||
      (span is TextSpan && (span.children?.any(_hasTextFragmentBox) ?? false));

  /// Whether [span] holds an inline box with `vertical-align: top` or
  /// `bottom` (through the link boxes and opacities around it).
  static bool _hasLineRelativeBox(InlineSpan span) {
    var found = false;
    span.visitChildren((child) {
      if (child is WidgetSpan) {
        Widget? widget = child.child;
        for (var depth = 0; widget != null && depth < 5; depth++) {
          if (widget is CssInlineBlockBaseline) {
            found = widget.lineAlign != null;
            break;
          }
          widget = switch (widget) {
            HtmlLinkBox(:final child) => child,
            SingleChildRenderObjectWidget(:final child) => child,
            _ => null,
          };
        }
      }
      return !found;
    });
    return found;
  }

  /// [content] followed by [blankLines] empty lines measured at the text
  /// scale of where it is placed. Static, so the builder closure captures
  /// only the styles, not the build session.
  static Widget _withBlankLines(
    Widget content,
    int blankLines,
    HtmlStyle containerStyle,
    TextStyle baseStyle,
  ) => Builder(
    builder: (context) {
      final height =
          blankLines *
          emptyLineHeight(
            containerStyle,
            baseStyle,
            textScaler: MediaQuery.textScalerOf(context),
          );
      final padded = Padding(
        padding: EdgeInsets.only(bottom: height),
        child: content,
      );
      if (SelectionContainer.maybeOf(context) == null) return padded;

      // Keep the line endings selectable without letting a text
      // paragraph with only newlines set the layout height.
      return Stack(
        fit: StackFit.passthrough,
        children: [
          padded,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height,
            child: Text('\n' * blankLines, style: baseStyle),
          ),
        ],
      );
    },
  );
}

/// [lines] empty lines of a block with [containerStyle], as tall as the
/// text scale of where they are placed makes a line of its text.
class _BlankLines extends StatelessWidget {
  const _BlankLines({
    required this.lines,
    required this.containerStyle,
    required this.baseStyle,
  });

  final int lines;
  final HtmlStyle containerStyle;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context) => SizedBox(
    height:
        lines *
        emptyLineHeight(
          containerStyle,
          baseStyle,
          textScaler:
              MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
        ),
  );
}
