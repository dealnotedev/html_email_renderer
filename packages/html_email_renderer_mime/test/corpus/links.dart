import 'dart:collection';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

/// Probes a sample of the message's links without opening their destinations.
///
/// Pass [links] from analysis at this viewport width and capture every
/// HtmlLinkCallbacks.onTap URL in [tapped]. Run after measuring geometry.
/// The probe scrolls the box reader to each sampled target.
/// `linksImageOnlyMissing` counts the part of `linksMissing` for which
/// blocking remote images may have left the link without a visible label.
Future<Map<String, int>> inspectLinks(
  WidgetTester tester,
  HtmlEmailController controller,
  List<String> tapped,
  Iterable<HtmlEmailLink> links, {
  int maxTaps = 8,
}) async {
  final candidates = links
      .where(
        (link) =>
            !link.isHidden &&
            link.info.fragment == null &&
            link.info.url.isNotEmpty &&
            (link.info.text.isNotEmpty || link.wrapsImage),
      )
      .toList();
  final targets = controller.isLaidOut && candidates.isNotEmpty && maxTaps > 0
      ? _targets(tester)
      : const <Object, Queue<_Target>>{};
  // Pair all occurrences before sampling. A repeated "Read more" may point
  // to a different article even after the first ten identical labels.
  final distinct = <String, _Target?>{
    for (final link in candidates) link.info.url: null,
  };
  final labelled = <String>{
    for (final link in candidates)
      if (link.info.text.isNotEmpty) link.info.url,
  };
  // Reserve image-only boxes first. A logo may point to the same URL as
  // an earlier inline link whose label is repeated later in the message.
  for (final link
      in candidates
          .where((l) => l.info.text.isEmpty)
          .followedBy(candidates.where((l) => l.info.text.isNotEmpty))) {
    final info = link.info;
    final blocks = targets[info.uri];
    final spans = targets[_label(info.text)];
    final queue = blocks != null && blocks.isNotEmpty ? blocks : spans;
    final target = queue == null || queue.isEmpty ? null : queue.removeFirst();
    distinct[info.url] ??= target;
  }
  final all = distinct.entries.toList();
  final count = maxTaps.clamp(0, all.length);
  var missing = 0;
  var imageOnlyMissing = 0;
  var unreachable = 0;
  var wrong = 0;
  var success = 0;
  for (var i = 0; i < count; i++) {
    final index = count == 1 ? 0 : (i * (all.length - 1) / (count - 1)).round();
    final expected = all[index].key;
    final target = all[index].value;
    if (target == null || !target.box.attached || !target.box.hasSize) {
      missing++;
      if (!labelled.contains(expected)) imageOnlyMissing++;
      continue;
    }
    final box = target.box;
    final rect = target.rect;
    box.showOnScreen(rect: rect);
    await tester.pump();
    final before = tapped.length;
    if (box.attached && box.hasSize && !rect.isEmpty) {
      final point = _tapPoint(tester, box, rect);
      if (point.isFinite) {
        await tester.tapAt(point);
        await tester.pump();
      }
    }
    if (tapped.length == before) {
      unreachable++;
    } else if (tapped.length != before + 1 || tapped.last != expected) {
      wrong++;
    } else {
      success++;
    }
  }
  return {
    'links': all.length,
    'linksSampled': count,
    'linksMissing': missing,
    'linksImageOnlyMissing': imageOnlyMissing,
    'linksUnreachable': unreachable,
    'linksWrongTarget': wrong,
    'linksTapped': success,
  };
}

typedef _Target = ({RenderBox box, Rect rect});

// The geometric centre can land on a glyph boundary or in a gap between
// table cells. Prefer the actual content. The probe sends one pointer tap.
Offset _tapPoint(WidgetTester tester, RenderBox box, Rect rect) {
  for (final x in const [.5, .25, .75]) {
    final point = box.localToGlobal(
      Offset(rect.left + rect.width * x, rect.center.dy),
    );
    if (!point.isFinite) continue;
    final path = tester.hitTestOnBinding(point).path;
    if (!path.any((e) => e.target == box)) continue;
    if (box is RenderParagraph && !path.any((e) => e.target is TextSpan)) {
      continue;
    }
    return point;
  }
  return box.localToGlobal(rect.center);
}

final _spaces = RegExp(r'[\s\u200B\u2060\u00AD]');

String _label(String text) => text.replaceAll(_spaces, '');

Map<Object, Queue<_Target>> _targets(WidgetTester tester) {
  final targets = <Object, Queue<_Target>>{};
  final widgets = find.byWidgetPredicate(
    (widget) =>
        widget is RichText ||
        (widget is Semantics && widget.properties.link == true),
  );
  for (final element in widgets.evaluate()) {
    final box = element.findRenderObject();
    if (box is! RenderBox || !box.hasSize) continue;
    // Buttons and image links expose their URI on the semantics widget.
    // Relative URLs and URLs with fragments can have only a visible label.
    if (element.widget case Semantics(:final properties)) {
      final (label, child) = _boxContent(element, box);
      final key = properties.linkUrl ?? label;
      (targets[key] ??= Queue()).add(child);
      continue;
    }
    if (box is! RenderParagraph) continue;
    final paragraph = box;
    // Inline links can span multiple styled runs. A single recognizer groups
    // the runs. Tap a glyph box, avoiding the whitespace between wrapped lines.
    final labels = <Object, StringBuffer>{};
    final rects = <Object, Rect>{};
    var offset = 0;
    paragraph.text.visitChildren((span) {
      final start = offset;
      if (span is! TextSpan) {
        offset++;
        return true;
      }
      final text = span.text ?? '';
      offset += text.length;
      final recognizer = span.recognizer;
      if (recognizer == null || text.isEmpty) return true;
      (labels[recognizer] ??= StringBuffer()).write(text);
      if (!rects.containsKey(recognizer) && text.trim().isNotEmpty) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: offset),
        );
        for (final box in boxes) {
          if (box.toRect().isEmpty) continue;
          rects[recognizer] = box.toRect();
          break;
        }
      }
      return true;
    });
    for (final entry in labels.entries) {
      (targets[_label(entry.value.toString())] ??= Queue()).add((
        box: paragraph,
        rect: rects[entry.key] ?? Rect.zero,
      ));
    }
  }
  return targets;
}

// The semantics box can include a button's non-clickable auto margins.
// Use its visible text (or image) as the hit point when available.
(String, _Target) _boxContent(Element element, RenderBox outer) {
  final label = StringBuffer();
  _Target? target;
  var nested = false;
  void collect(Element node) {
    // Broken HTML may nest independent links inside a linked table.
    // Never use an inner action to verify the outer one.
    if (node.widget case Semantics(
      :final properties,
    ) when properties.link == true) {
      nested = true;
      return;
    }
    if (node.widget case RichText(:final text)) {
      label.write(
        text.toPlainText(
          includeSemanticsLabels: false,
          includePlaceholders: false,
        ),
      );
      final paragraph = node.findRenderObject();
      if (target == null && paragraph is RenderParagraph && paragraph.hasSize) {
        var offset = 0;
        text.visitChildren((span) {
          if (span is! TextSpan) {
            offset++;
            return true;
          }
          final start = offset;
          final run = span.text ?? '';
          offset += run.length;
          if (span.recognizer != null) {
            nested = true;
            return true;
          }
          if (run.trim().isEmpty) return true;
          for (final box in paragraph.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: offset),
          )) {
            if (box.toRect().isEmpty) continue;
            target = (box: paragraph, rect: box.toRect());
            return false;
          }
          return true;
        });
      }
    } else if (target == null && node.widget is LeafRenderObjectWidget) {
      // Both decoded images and blocked image placeholders are leaves.
      // The centre of a float's full line can hit a neighbouring link.
      final box = node.findRenderObject();
      if (box is RenderBox && box.hasSize && !box.size.isEmpty) {
        target = (box: box, rect: Offset.zero & box.size);
      }
    }
    node.visitChildElements(collect);
  }

  element.visitChildElements(collect);
  return (
    _label(label.toString()),
    target ?? (box: outer, rect: nested ? Rect.zero : Offset.zero & outer.size),
  );
}
