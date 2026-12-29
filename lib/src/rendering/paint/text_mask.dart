/// Backgrounds painted through text (`background-clip: text`): the text of
/// a box as a mask, and the painting through it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../layout/inline_box_fragments.dart' show RenderInlineBoxDecorations;
import '../layout/shifted_text.dart';

/// Paints [background] in [bounds] through the glyphs that [mask] draws.
///
/// This takes two offscreen layers of the size of [bounds]: the caller
/// first makes sure there is text to paint through.
void paintThroughMask(
  Canvas canvas,
  Rect bounds, {
  required void Function(Canvas canvas) background,
  required void Function(Canvas canvas) mask,
  double opacity = 1,
}) {
  canvas.save();
  canvas.clipRect(bounds);
  canvas.saveLayer(
    bounds,
    Paint()..color = const Color(0xff000000).withValues(alpha: opacity),
  );
  background(canvas);
  // Without bounds: every pixel of the background outside the glyphs goes.
  canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstIn);
  mask(canvas);
  canvas.restore();
  canvas.restore();
  canvas.restore();
}

/// The text inside a box that its background shows through: every run whose
/// own colour is not opaque, of all paragraphs in the box (nested blocks and
/// inline boxes included). Opaque text covers the background, and hidden
/// text shows none.
///
/// The paragraphs keep drawing their own text; the mask draws a second
/// layout of it, identical line for line, which is kept until a paragraph
/// changes.
class CssTextMask {
  /// Creates an empty mask; [update] fills it.
  CssTextMask() {
    PaintingBinding.instance.systemFonts.addListener(_clear);
  }

  final _texts = <RenderParagraph, _MaskText>{};
  var _parts = <void Function(Canvas canvas)>[];

  /// How many paragraphs were laid out for a mask; for tests.
  @visibleForTesting
  static int debugLayoutCount = 0;

  void _clear() {
    for (final text in _texts.values) {
      text.dispose();
    }
    _texts.clear();
    _parts = [];
  }

  /// Releases the layouts.
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_clear);
    _clear();
  }

  /// Finds the text of the box [root], or only the [ranges] (in order) of
  /// the text of [paragraph], one of its descendants. Returns whether any
  /// shows the background. Called while painting.
  bool update(
    RenderBox root, {
    RenderParagraph? paragraph,
    List<(int, int)>? ranges,
  }) {
    _parts = [];
    final seen = <RenderParagraph>{};
    if (paragraph == null) {
      _visit(root, Matrix4.identity(), null, seen);
    } else {
      _visitParagraph(
        paragraph,
        paragraph.getTransformTo(root),
        null,
        seen,
        ranges: ranges,
      );
    }
    _texts.removeWhere((paragraph, text) {
      if (seen.contains(paragraph)) return false;
      text.dispose();
      return true;
    });
    return _parts.isNotEmpty;
  }

  /// Draws the text found by [update], opaque, in the coordinates of its
  /// root.
  void paint(Canvas canvas) {
    for (final part in _parts) {
      part(canvas);
    }
  }

  void _add(Matrix4 transform, Rect? clip, void Function(Canvas canvas) paint) {
    _parts.add((canvas) {
      canvas.save();
      if (clip != null) canvas.clipRect(clip);
      canvas.transform(transform.storage);
      paint(canvas);
      canvas.restore();
    });
  }

  /// Visits [node], which [transform] places in the root, inside [clip] (in
  /// the root's coordinates).
  void _visit(
    RenderObject node,
    Matrix4 transform,
    Rect? clip,
    Set<RenderParagraph> seen,
  ) {
    // Boxes that are laid out but draw nothing.
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderOpacity && node.opacity == 0) return;
    if (node is RenderParagraph) {
      _visitParagraph(node, transform, clip, seen);
      return;
    }
    if (node is RenderInlineBoxDecorations && node.hasMaskLines()) {
      _add(transform, clip, node.paintMaskLines);
    }
    node.visitChildren(
      (child) => _visitChild(node, child, transform, clip, seen),
    );
  }

  void _visitChild(
    RenderObject node,
    RenderObject child,
    Matrix4 transform,
    Rect? clip,
    Set<RenderParagraph> seen,
  ) {
    final data = child.parentData;
    // An inline box that the paragraph's line limit cut off.
    if (data is TextParentData && data.offset == null) return;
    var childClip = clip;
    if (node.describeApproximatePaintClip(child) case final own?) {
      final rect = MatrixUtils.transformRect(transform, own);
      childClip = clip == null ? rect : clip.intersect(rect);
      if (childClip.isEmpty) return;
    }
    final placed = transform.clone();
    node.applyPaintTransform(child, placed);
    // A child that is not painted (a positioned box shown nowhere).
    if (placed.isZero()) return;
    _visit(child, placed, childClip, seen);
  }

  void _visitParagraph(
    RenderParagraph paragraph,
    Matrix4 transform,
    Rect? clip,
    Set<RenderParagraph> seen, {
    List<(int, int)>? ranges,
  }) {
    if (!paragraph.hasSize) return;
    seen.add(paragraph);
    final key = _MaskText.keyOf(paragraph, ranges);
    var text = _texts[paragraph];
    if (text == null || !text.matches(key)) {
      text?.dispose();
      text = _texts[paragraph] = _MaskText(paragraph, key, ranges);
    }
    final painted = text;
    if (painted.isNotEmpty) {
      final overflows =
          paragraph.overflow != TextOverflow.visible &&
          (paragraph.textSize.width > paragraph.size.width ||
              paragraph.textSize.height > paragraph.size.height);
      final size = paragraph.size;
      _add(transform, clip, (canvas) {
        if (overflows) canvas.clipRect(Offset.zero & size);
        painted.paint(canvas);
      });
    }
    // The boxes in the ranges: the text before one gives its offset.
    var index = 0;
    var range = 0;
    final offsets = text.boxOffsets;
    paragraph.visitChildren((child) {
      final offset = index < offsets.length ? offsets[index] : 0;
      index++;
      if (ranges != null) {
        while (range < ranges.length && ranges[range].$2 <= offset) {
          range++;
        }
        if (range == ranges.length || offset < ranges[range].$1) return;
      }
      _visitChild(paragraph, child, transform, clip, seen);
    });
  }
}

/// Where the text of [paragraph] from [start] to [end] lies: a mask of other
/// text too shows only what is in there.
Path textAreaOf(RenderParagraph paragraph, int start, int end) {
  final path = Path();
  Rect? line;
  for (final box in paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: end),
  )) {
    final rect = box.toRect();
    // Runs beside each other are one piece: a glyph may reach into the next.
    if (line != null &&
        ((rect.left - line.right).abs() < 0.5 ||
            (rect.right - line.left).abs() < 0.5) &&
        rect.top < line.bottom &&
        rect.bottom > line.top) {
      line = line.expandToInclude(rect);
      continue;
    }
    if (line != null) path.addRect(line.inflate(1));
    line = rect;
  }
  // The background ends at the very edge already.
  if (line != null) path.addRect(line.inflate(1));
  return path;
}

/// The mask layouts of one paragraph: one, and one for each translation of
/// its shifted text.
class _MaskText {
  _MaskText(RenderParagraph paragraph, this._key, List<(int, int)>? ranges) {
    final text = paragraph.text;
    final placeholders = <PlaceholderDimensions>[];
    var measured = false;
    for (final shift in {Offset.zero, ...textShiftsOf(text)}) {
      final mask = textMaskOf(text, shift: shift, ranges: ranges);
      if (mask == null) continue;
      if (!measured) {
        measured = true;
        placeholders.addAll(placeholderDimensionsOf(paragraph, painting: true));
      }
      CssTextMask.debugLayoutCount++;
      _painters.add((
        shift,
        layoutLikeParagraph(paragraph, mask, placeholders),
      ));
    }
    if (paragraph.childCount > 0) {
      var offset = 0;
      text.visitChildren((span) {
        if (span is PlaceholderSpan) boxOffsets.add(offset);
        offset += span is TextSpan ? span.text?.length ?? 0 : 1;
        return true;
      });
    }
  }

  final List<Object?> _key;
  final _painters = <(Offset, TextPainter)>[];

  /// The text offsets of the paragraph's inline boxes.
  final boxOffsets = <int>[];

  /// What the layout of [paragraph]'s text depends on.
  static List<Object?> keyOf(
    RenderParagraph paragraph,
    List<(int, int)>? ranges,
  ) {
    final boxes = <Size>[];
    paragraph.visitChildren((child) => boxes.add((child as RenderBox).size));
    return [
      paragraph.text,
      paragraph.constraints,
      paragraph.textAlign,
      paragraph.textDirection,
      paragraph.textScaler,
      paragraph.softWrap,
      paragraph.overflow,
      paragraph.maxLines,
      paragraph.locale,
      paragraph.strutStyle,
      paragraph.textWidthBasis,
      paragraph.textHeightBehavior,
      ranges?.length,
      ...?ranges,
      ...boxes,
    ];
  }

  bool matches(List<Object?> key) => listEquals(key, _key);

  bool get isNotEmpty => _painters.isNotEmpty;

  void paint(Canvas canvas) {
    for (final (shift, painter) in _painters) {
      painter.paint(canvas, shift);
    }
  }

  void dispose() {
    for (final (_, painter) in _painters) {
      painter.dispose();
    }
    _painters.clear();
  }
}
