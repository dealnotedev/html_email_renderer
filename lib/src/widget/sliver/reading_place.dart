/// Where the reader is in a message shown as a sliver, so that the message
/// can change (planned again, restyled, its images shown, a quote
/// unfolded) or be left and shown again without the reader losing their
/// place. A scroll offset alone does not say it: while the extents of the
/// chunks above are estimates, the same offset shows another paragraph.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../rendering/text_wrapping.dart' show selectionFiller;

/// A paragraph on screen, described so that it is found again among
/// render objects built anew.
@internal
@immutable
final class HtmlPlaceMark {
  const HtmlPlaceMark._({
    required this.chunk,
    required this.chunkTop,
    required this.text,
    required this.occurrence,
    required this.before,
    required this.top,
    required this.height,
    this.counted = true,
  });

  /// The chunk it is in, or [HtmlReadingPlace.whole].
  final int chunk;

  /// The top of that chunk, from the top of the viewport.
  final double chunkTop;

  /// Its text, as [HtmlReadingPlace.comparable] gives it.
  final String text;

  /// How many paragraphs of its chunk with the same text come before it.
  final int occurrence;

  /// How much text of its chunk comes before it.
  final int before;

  /// Its top, from the top of the viewport.
  final double top;

  /// Its height.
  final double height;

  /// Whether [occurrence] counts in [chunk]; not when a message in chunks
  /// was built again as one piece, or the other way round.
  final bool counted;

  HtmlPlaceMark _inChunk(int? chunk, int before) => HtmlPlaceMark._(
    chunk: chunk ?? HtmlReadingPlace.whole,
    chunkTop: chunkTop,
    text: text,
    occurrence: occurrence,
    before: before,
    top: top,
    height: height,
    counted:
        counted && (chunk == null) == (this.chunk == HtmlReadingPlace.whole),
  );

  /// Where the top of the paragraph belongs when it is [height] high: where
  /// it was, or, with its first lines above the viewport, as far above as
  /// keeps the same part of it at the viewport's top.
  double _topFor(double height) =>
      top >= 0 || this.height <= 0 ? top : top / this.height * height;
}

/// The reader's place: the first paragraphs on screen.
@internal
@immutable
final class HtmlReadingPlace {
  const HtmlReadingPlace._(this.marks, this.chunk, this.chunkTop);

  /// The chunk of the paragraphs of a message built as one piece.
  static const whole = -1;

  /// Several, as the first may be gone after a change (the text of an image
  /// placeholder, a folded quote).
  static const _maxMarks = 4;

  /// The first paragraphs on screen, in order.
  final List<HtmlPlaceMark> marks;

  /// The chunk to keep in place: the first paragraph's, else the first on
  /// screen.
  final int chunk;

  /// The top of [chunk], from the top of the viewport.
  final double chunkTop;

  /// The place in [message] as it is laid out, with the viewport's top at
  /// [top] in its paint coordinates and [extent] high; null when nothing of
  /// the message is there.
  static HtmlReadingPlace? read(
    RenderObject message, {
    required double top,
    required double extent,
  }) {
    final marks = <HtmlPlaceMark>[];
    (int, double)? first;
    _Walk(
      enter: (box) =>
          marks.length < _maxMarks &&
          box.bottom > top + 1 &&
          box.top < top + extent,
      onChunk: (box) => first ??= (box.chunk, box.top - top),
      onParagraph: (paragraph, box) {
        final text = _textOf(paragraph);
        if (text.isEmpty) return true;
        final (occurrence, before) = _before(
          message,
          paragraph,
          text,
          box.chunk,
        );
        marks.add(
          HtmlPlaceMark._(
            chunk: box.chunk,
            chunkTop: box.chunkTop - top,
            text: text,
            occurrence: occurrence,
            before: before,
            top: box.top - top,
            height: box.bottom - box.top,
          ),
        );
        return false;
      },
    ).visit(message);
    if (marks.isNotEmpty) {
      return HtmlReadingPlace._(marks, marks.first.chunk, marks.first.chunkTop);
    }
    return switch (first) {
      (final chunk, final chunkTop) => HtmlReadingPlace._(
        const [],
        chunk,
        chunkTop,
      ),
      null => null,
    };
  }

  static String _textOf(RenderParagraph paragraph, {bool whole = false}) =>
      comparable(
        paragraph.text.toPlainText(includeSemanticsLabels: false),
        whole: whole,
      );

  /// How many paragraphs of [chunk] with the [text] of [paragraph] come
  /// before it, and how much text.
  static (int, int) _before(
    RenderObject message,
    RenderParagraph paragraph,
    String text,
    int chunk,
  ) {
    var count = 0;
    var length = 0;
    var reached = false;
    _Walk(
      enter: (box) => !reached && box.chunk == chunk,
      onParagraph: (other, _) {
        if (reached) return false;
        if (identical(other, paragraph)) {
          reached = true;
        } else {
          final before = _textOf(other, whole: true);
          length += before.length;
          if (_shortened(before) == text) count++;
        }
        return !reached;
      },
    ).visit(message);
    return (count, length);
  }

  /// How far down the reader's paragraph is from where it was in
  /// [message], laid out again with the viewport's top at its top; null
  /// when none of [marks] is there any more.
  double? movedIn(RenderObject message) {
    final shift = _shiftIn(message);
    for (final mark in marks) {
      double? moved;
      var resized = false;
      var seen = 0;
      var length = 0;
      var nearest = 0;
      _Walk(
        enter: (box) => mark.chunk == whole || box.chunk == mark.chunk,
        onParagraph: (paragraph, box) {
          if (mark.counted && seen > mark.occurrence) return false;
          final text = _textOf(paragraph, whole: true);
          final away = (length - mark.before - shift).abs();
          length += text.length;
          if (_shortened(text) != mark.text) return true;
          final height = box.bottom - box.top;
          final by = box.top - mark._topFor(height);
          // The nearest in the text, when they cannot be counted.
          if (mark.counted || moved == null || away < nearest) {
            moved = by;
            nearest = away;
            resized = (height - mark.height).abs() > 0.5;
          }
          seen++;
          return false;
        },
      ).visit(message);
      if (moved case final by?) {
        return mark.top > 0 && resized
            ? by + _textAbove(message, mark, by)
            : by;
      }
    }
    return null;
  }

  /// The mark that is least likely to be in the message twice.
  HtmlPlaceMark? get _longest => marks.isEmpty
      ? null
      : marks.reduce((a, b) => b.text.length > a.text.length ? b : a);

  /// How much further in the text of [message] than [HtmlPlaceMark.before]
  /// says the marks are, when it was split and is one piece now: that counts
  /// hidden text too.
  int _shiftIn(RenderObject message) {
    final mark = _longest;
    if (mark == null || mark.counted || mark.chunk != whole) return 0;
    int? shift;
    var length = 0;
    _Walk(
      enter: (_) => true,
      onParagraph: (paragraph, _) {
        final text = _textOf(paragraph, whole: true);
        final by = length - mark.before;
        length += text.length;
        if (_shortened(text) == mark.text &&
            (shift == null || by.abs() < shift!.abs())) {
          shift = by;
        }
        return true;
      },
    ).visit(message);
    return shift ?? 0;
  }

  /// In a smaller text style less space is above the paragraph [mark], and
  /// the end of the one before it would come on screen: how much of it is,
  /// with the viewport's top at [top].
  static double _textAbove(
    RenderObject message,
    HtmlPlaceMark mark,
    double top,
  ) {
    final first = read(message, top: top, extent: mark.top)?.marks.firstOrNull;
    if (first == null || first.top >= 0 || first.text == mark.text) return 0;
    // One that ends lower is beside it (a cell of the same row).
    final end = first.top + first.height;
    return end <= mark.top ? end : 0;
  }

  /// This place in the message split again: [chunkOf] gives the chunk a
  /// mark (null: [chunk] itself) is in now, or null when the message is
  /// built as one piece, and how much of its text comes before the mark. It
  /// looks for the mark `shift` further in the text than where it was, and
  /// returns how much further it is.
  HtmlReadingPlace rechunked(
    ({int? chunk, int before, int shift}) Function(
      int chunk,
      HtmlPlaceMark? mark,
      int shift,
    )
    chunkOf,
  ) {
    final longest = _longest;
    if (longest == null) {
      return HtmlReadingPlace._(
        marks,
        chunkOf(chunk, null, 0).chunk ?? whole,
        chunkTop,
      );
    }
    final shift = chunkOf(longest.chunk, longest, 0).shift;
    final moved = [
      for (final mark in marks)
        switch (chunkOf(mark.chunk, mark, shift)) {
          (:final chunk, :final before, shift: _) => mark._inChunk(
            chunk,
            before,
          ),
        },
    ];
    return HtmlReadingPlace._(moved, moved.first.chunk, chunkTop);
  }

  static final _ignored = RegExp(
    '[\\s\ufffc\u200b-\u200f\u2028-\u202e\u2060-\u2069\ufeff$selectionFiller]',
  );

  /// [text] without what may differ between two builds of a paragraph:
  /// white space and break opportunities, isolates, the places of inline
  /// boxes and images, and letter case (`text-transform`). At most its
  /// first 200 characters unless [whole]: a place may outlive its message's
  /// view.
  static String comparable(String text, {bool whole = false}) {
    final compared = text.replaceAll(_ignored, '').toLowerCase();
    return whole ? compared : _shortened(compared);
  }

  static String _shortened(String text) =>
      text.length <= 200 ? text : text.substring(0, 200);
}

/// A box met by a [_Walk]: its edges in the paint coordinates of the
/// message, and the chunk around it.
typedef _Box = ({double top, double bottom, int chunk, double chunkTop});

/// Visits the paragraphs of a message laid out as a sliver, in order.
class _Walk {
  _Walk({required this.enter, required this.onParagraph, this.onChunk});

  /// Whether to look into a box.
  final bool Function(_Box box) enter;

  /// Called with each paragraph; returns whether to look into its inline
  /// boxes.
  final bool Function(RenderParagraph paragraph, _Box box) onParagraph;

  /// Called with each chunk entered.
  final void Function(_Box box)? onChunk;

  final _transform = Matrix4.identity();

  void visit(RenderObject message) =>
      _children(message, 0, 1, HtmlReadingPlace.whole, 0);

  void _children(
    RenderObject parent,
    double origin,
    double scale,
    int chunk,
    double chunkTop,
  ) {
    parent.visitChildren((child) {
      _transform.setIdentity();
      parent.applyPaintTransform(child, _transform);
      final childScale = scale * _transform.storage[5];
      // A chunk kept alive off screen is not laid out in the message.
      if (childScale == 0) return;
      final top = origin + scale * _transform.storage[13];
      var childChunk = chunk;
      var childChunkTop = chunkTop;
      final starts =
          chunk == HtmlReadingPlace.whole &&
          parent is RenderSliverMultiBoxAdaptor;
      if (starts) {
        childChunk = parent.indexOf(child as RenderBox);
        childChunkTop = top;
      }
      if (child is RenderBox) {
        if (!child.hasSize) return;
        final box = (
          top: top,
          bottom: top + childScale * child.size.height,
          chunk: childChunk,
          chunkTop: childChunkTop,
        );
        if (box.bottom <= box.top || !enter(box)) return;
        if (starts) onChunk?.call(box);
        if (child is RenderParagraph && !onParagraph(child, box)) return;
      }
      _children(child, top, childScale, childChunk, childChunkTop);
    });
  }
}

/// What a message leaves in the [PageStorage] of its scroll view, next to
/// the scroll offset the view itself stores there.
@internal
@immutable
final class HtmlStoredPlace {
  const HtmlStoredPlace({
    required this.source,
    required this.message,
    required this.width,
    required this.extent,
    required this.offset,
    required this.place,
  });

  /// A hash of the message's HTML or plain text; null when it was prepared
  /// or awaited.
  final int? source;

  /// A hash of the text of the parsed message.
  final int message;

  /// The width it was laid out at.
  final double width;

  /// Its scroll extent.
  final double extent;

  /// How far the viewport's top was into the message.
  final double offset;

  /// The reader's place, when they were in the message.
  final HtmlReadingPlace? place;
}

/// Where a message's [HtmlStoredPlace] is kept: the bucket of the scroll
/// view, under the [PageStorageKey]s around it (as the scroll view stores
/// its offset) and what tells the message from others in the same view.
@internal
@immutable
final class HtmlPlaceStorage {
  const HtmlPlaceStorage._(this._bucket, this._keys, this._slot);

  final PageStorageBucket _bucket;
  final List<Key> _keys;
  final Object? _slot;

  /// The storage around [context]; null without a [PageStorageKey] above
  /// it, as the scroll view then stores no offset either.
  static HtmlPlaceStorage? of(BuildContext context, Object? slot) {
    final bucket = PageStorage.maybeOf(context);
    if (bucket == null) return null;
    final keys = <Key>[];
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is PageStorage) return false;
      if (widget.key case final PageStorageKey<dynamic> key) keys.add(key);
      return true;
    });
    return keys.isEmpty ? null : HtmlPlaceStorage._(bucket, keys, slot);
  }

  HtmlStoredPlace? read(BuildContext context) =>
      switch (_bucket.readState(context, identifier: this)) {
        final HtmlStoredPlace place => place,
        _ => null,
      };

  void write(BuildContext context, HtmlStoredPlace place) =>
      _bucket.writeState(context, place, identifier: this);

  @override
  bool operator ==(Object other) =>
      other is HtmlPlaceStorage &&
      other._slot == _slot &&
      listEquals(other._keys, _keys);

  @override
  int get hashCode => Object.hash(_slot, Object.hashAll(_keys));
}
