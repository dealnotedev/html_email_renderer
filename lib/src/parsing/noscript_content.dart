import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'html_nesting_limiter.dart';

/// The content of `<noscript>` as a mail view with scripting disabled reads
/// it. `package:html` tokenizes `<noscript>` like a scripting browser, so
/// its content arrives as one raw text node. Internal to `HtmlEmailParser`
/// and `HtmlSanitizer`.
@internal
abstract final class HtmlNoscriptContent {
  /// The elements whose content was parsed: text in them is text, not
  /// markup, so it must not be parsed again.
  static final _parsed = Expando<bool>('parsed noscript');

  /// Parses the raw text of [noscript] as HTML nested at most [maxDepth]
  /// deep and takes it out of the element: the nodes to put in its place,
  /// and the number of flattened start tags.
  static ({List<dom.Node> nodes, int flattenedTags}) parse(
    dom.Element noscript, {
    required int maxDepth,
  }) {
    _parsed[noscript] = true;
    final source = noscript.nodes.whereType<dom.Text>().map((t) => t.text);
    final scan = limitHtmlNesting(source.join(), maxDepth: maxDepth);
    noscript.nodes.clear();
    // `package:html` moves the top-level nodes of a fragment one by one,
    // each after a search among all of them. A wrapper makes them one
    // node; its name is random, so that the content cannot close it.
    final wrapper = 'x-${math.Random().nextInt(1 << 30)}';
    final top = html_parser
        .parseFragment('<$wrapper>${scan.html}', container: 'div')
        .nodes;
    final nodes = [...top.first.nodes, ...top.skip(1)];
    top.first.nodes.clear();
    return (nodes: nodes, flattenedTags: scan.flattenedTags);
  }

  /// Replaces the raw text of every `<noscript>` in [root] ([root]
  /// included) by its parsed content; one nested deeper than
  /// [htmlNoscriptLevels] is removed. Returns the number of flattened start
  /// tags. An element parsed before is left alone.
  static int expand(dom.Node root, {required int maxDepth}) {
    var flattened = 0;
    final pending = <(dom.Node, int)>[(root, 0)];
    while (pending.isNotEmpty) {
      final (node, level) = pending.removeLast();
      var inner = level;
      if (node is dom.Element && node.localName == 'noscript') {
        if (level >= htmlNoscriptLevels) {
          node.remove();
          continue;
        }
        inner++;
        if (_parsed[node] != true &&
            node.nodes.every((child) => child is dom.Text)) {
          final content = parse(node, maxDepth: maxDepth);
          node.nodes.addAll(content.nodes);
          flattened += content.flattenedTags;
        }
      }
      for (final child in node.nodes) {
        pending.add((child, inner));
      }
    }
    return flattened;
  }
}
